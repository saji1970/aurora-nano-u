// Aurora G1 rev 1: port for the micro-LED projector (JBD 0.13", 640 x 480,
// green, 16 levels), over SPI or QSPI. The projector keeps the picture itself, so
// it is only sent when it has changed, and the RAM is left alone in between.
//
// On start the hardware reads an RGB565 picture from RAM, turns it into 4-bit
// grey and sends it:   opcode, 3 bytes position (y << 10 | x), 0xFF, pixels (left
// pixel in the high half of a byte), one closing byte; then the "show" opcode.
// SCK stops while the RAM is slow, so a busy RAM delays a picture but cannot
// spoil it. Everything else (start-up commands, brightness, identity) is sent by
// software with the BYTE register.
//
//   0x00 CTRL    bit0 start a picture (write 1), bit1 irq enable, bit2 pixels on
//                four lines, bit3 grey = brightest of R, G, B instead of luminance,
//                [15:8] clocks per half SCK period, minus 1
//   0x04 STATUS  bit0 busy, bit1 picture sent (write 1 to clear)
//   0x08 ADDR    picture in RAM, 8-byte aligned (row 0)
//   0x0C STRIDE  bytes per row, multiple of 8
//   0x10 SIZE    [11:0] width, multiple of 4   [27:16] rows to send
//   0x14 FIRST   first row to send
//   0x18 OPCODE  [7:0] pixels, [15:8] show
//   0x1C BYTE    write: send [7:0]; bit8 keeps the projector selected afterwards.
//                read: the byte that came back
//   0x20 FRAMES  pictures sent
//   0x24 ID      "PNL1"
//
// SPI mode 3. One line: D0 out, D1 in. Four lines: D3 is the high bit.
`default_nettype none

module g1r1_panel #(
    parameter int FIFO_AW = 5                 // 32 words of 64 bits
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [31:0] wdata,
    output logic        ack,
    output logic [31:0] rdata,
    output wire         irq,
    // memory read port
    output wire         m_req,
    output wire  [31:0] m_addr,
    input  wire         m_gnt,
    input  wire         m_rvalid,
    input  wire  [63:0] m_rdata,
    // projector
    output logic        disp_sck,
    output logic        disp_cs_n,
    output logic [3:0]  disp_d_o,
    output logic [3:0]  disp_d_oe,
    input  wire  [3:0]  disp_d_i
);
    logic        ie, quad, peak, done;
    logic [7:0]  div, op_pix, op_show, rx;
    logic [31:0] base, frames;
    logic [15:0] stride;
    logic [11:0] width, rows;
    logic [9:0]  first;
    assign irq = ie && done;

    // ------------------------------------------------ byte shifter
    // `b_load` hands over a byte while `b_ready`; the next one follows without a gap.
    logic        b_load, b_quad, b_ready;
    logic [7:0]  b_data;
    logic        sh_act, sh_quad;
    logic [7:0]  sh;
    logic [2:0]  sh_n;                        // clocks of SCK left, minus 1
    logic [7:0]  dcnt;
    logic [1:0]  din;
    always_ff @(posedge clk) din <= {din[0], disp_d_i[1]};
    wire half    = (dcnt == 8'd0);
    wire sh_last = sh_act && half && disp_sck && sh_n == 3'd0;       // end of the last high phase
    assign b_ready = !sh_act || sh_last;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            sh_act <= 1'b0; sh_quad <= 1'b0; sh <= '0; sh_n <= '0; dcnt <= '0; rx <= '0;
            disp_sck <= 1'b1; disp_d_o <= 4'b1101; disp_d_oe <= 4'b1101;
        end else begin
            dcnt <= half ? div : dcnt - 8'd1;
            if (b_load && b_ready) begin
                sh_act <= 1'b1; sh_quad <= b_quad; sh_n <= b_quad ? 3'd1 : 3'd7;
                disp_sck <= 1'b0; dcnt <= div;
                if (b_quad) begin disp_d_o <= b_data[7:4]; disp_d_oe <= 4'b1111; sh <= {b_data[3:0], 4'd0}; end
                else begin disp_d_o <= {3'b110, b_data[7]}; disp_d_oe <= 4'b1101; sh <= {b_data[6:0], 1'b0}; end
            end else if (sh_act && half) begin
                if (!disp_sck) disp_sck <= 1'b1;
                else if (sh_n == 3'd0) sh_act <= 1'b0;
                else begin
                    disp_sck <= 1'b0; sh_n <= sh_n - 3'd1;
                    disp_d_o <= sh_quad ? sh[7:4] : {3'b110, sh[7]};
                    sh <= sh_quad ? sh << 4 : sh << 1;
                end
            end
            // sampled at the end of the high phase: the projector changes its answer after SCK falls
            if (sh_act && half && disp_sck && !sh_quad) rx <= {rx[6:0], div == 8'd0 ? disp_d_i[1] : din[1]};
        end
    end

    // ------------------------------------------------ picture from RAM
    logic [63:0]        fifo [0:(1<<FIFO_AW)-1];
    logic [FIFO_AW-1:0] wp, rp;
    logic [FIFO_AW:0]   cnt, resv;            // filled; filled + requested
    logic               start, active, fetching, filling;
    logic [31:0]        la, fa;
    logic [11:0]        frow;
    logic [9:0]         wleft;                // words left in this row
    wire                room  = (resv != (FIFO_AW+1)'(1 << FIFO_AW));
    assign m_req  = fetching && room && filling;
    assign m_addr = fa;
    wire                issue = m_req && m_gnt;
    logic               pop;
    logic               second;               // second byte of the word at the head
    wire [63:0]         word = fifo[rp];
    wire                have = (cnt != '0);

    function automatic logic [3:0] grey(input logic [15:0] p, input logic brightest);
        logic [7:0] r, g, b, m; logic [15:0] y;
        r = {p[15:11], p[15:13]}; g = {p[10:5], p[10:9]}; b = {p[4:0], p[4:2]};
        m = (r > g) ? r : g; if (b > m) m = b;
        y = 16'(r) * 16'd77 + 16'(g) * 16'd150 + 16'(b) * 16'd29;
        return brightest ? m[7:4] : y[15:12];
    endfunction
    wire [31:0] pair = second ? word[63:32] : word[31:0];
    wire [7:0]  pix  = {grey(pair[15:0], peak), grey(pair[31:16], peak)};

    always_ff @(posedge clk) begin
        if (m_rvalid) fifo[wp] <= m_rdata;
        if (!rst_n) begin
            wp <= '0; rp <= '0; cnt <= '0; resv <= '0; fetching <= 1'b0; filling <= 1'b0; la <= '0; fa <= '0; frow <= '0; wleft <= '0;
        end else begin
            if (start) begin
                la <= base; fa <= base; frow <= rows; wleft <= width[11:2]; fetching <= 1'b1;
            end else if (issue) begin
                fa <= fa + 32'd8; wleft <= wleft - 10'd1;
                if (wleft == 10'd1) begin
                    la <= la + 32'(stride); fa <= la + 32'(stride); wleft <= width[11:2];
                    frow <= frow - 12'd1; if (frow == 12'd1) fetching <= 1'b0;
                end
            end
            if (!room) filling <= 1'b0;       // long bursts only
            else if (resv <= (FIFO_AW+1)'(1 << (FIFO_AW-1))) filling <= 1'b1;
            if (m_rvalid) wp <= wp + 1'b1;
            if (pop)      rp <= rp + 1'b1;
            cnt  <= cnt  + (FIFO_AW+1)'(m_rvalid) - (FIFO_AW+1)'(pop);
            resv <= resv + (FIFO_AW+1)'(issue)    - (FIFO_AW+1)'(pop);
        end
    end

    // ------------------------------------------------ sequence
    typedef enum logic [2:0] {IDLE, HEAD, PIXELS, CLOSE, GAP1, SHOW, GAP2, MANUAL} state_t;
    state_t      st;
    logic [2:0]  hn;
    logic [22:0] left;                        // pixel bytes left
    logic [4:0]  gap;
    logic        keep;                        // software keeps the projector selected
    logic [7:0]  man;
    wire  [18:0] pos = {first[8:0], 10'd0};
    always_comb begin
        b_load = 1'b0; b_quad = 1'b0; b_data = 8'h00; pop = 1'b0;
        case (st)
            HEAD: begin
                b_load = 1'b1;
                case (hn)
                    3'd0: b_data = op_pix;
                    3'd1: b_data = {5'd0, pos[18:16]};
                    3'd2: b_data = pos[15:8];
                    3'd3: b_data = pos[7:0];
                    default: b_data = 8'hFF;
                endcase
            end
            PIXELS: begin b_load = have; b_quad = quad; b_data = pix; pop = have && b_ready && second; end
            CLOSE:  begin b_load = (hn == 3'd0); b_quad = quad; end
            SHOW:   begin b_load = (hn == 3'd0); b_data = op_show; end
            MANUAL: begin b_load = (hn == 3'd0); b_data = man; end
            default: ;
        endcase
    end

    wire acc = req && !ack;
    wire wr  = acc && we;
    assign start = wr && addr[5:2] == 4'd0 && wdata[0] && st == IDLE && width[11:2] != '0 && rows != '0;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            st <= IDLE; hn <= '0; left <= '0; gap <= '0; keep <= 1'b0; man <= '0; second <= 1'b0; disp_cs_n <= 1'b1;
            ack <= 1'b0; rdata <= '0; {ie, quad, peak, done} <= '0; div <= 8'd1;
            op_pix <= 8'h02; op_show <= 8'h97; base <= '0; frames <= '0; stride <= '0; width <= '0; rows <= '0; first <= '0;
        end else begin
            case (st)
            IDLE: ;
            HEAD: if (b_ready) begin
                hn <= hn + 3'd1;
                if (hn == 3'd4) begin hn <= '0; st <= PIXELS; end
            end
            PIXELS: if (b_load && b_ready) begin
                second <= !second; left <= left - 23'd1;
                if (left == 23'd1) st <= CLOSE;
            end
            CLOSE, SHOW, MANUAL: if (b_ready) begin
                // first the byte is handed over, then its end is awaited
                if (hn == 3'd0) hn <= 3'd1;
                else begin
                    hn <= '0; gap <= '1;
                    if (st == MANUAL) begin if (!keep) disp_cs_n <= 1'b1; st <= GAP2; end
                    else begin disp_cs_n <= 1'b1; st <= (st == CLOSE) ? GAP1 : GAP2; end
                    if (st == SHOW) begin done <= 1'b1; frames <= frames + 32'd1; end
                end
            end
            GAP1: begin gap <= gap - 5'd1; if (gap == '0) begin disp_cs_n <= 1'b0; st <= SHOW; end end
            GAP2: begin gap <= gap - 5'd1; if (gap == '0) st <= IDLE; end
            default: st <= IDLE;
            endcase

            if (start) begin st <= HEAD; hn <= '0; second <= 1'b0; disp_cs_n <= 1'b0; left <= 23'(width[11:1]) * 23'(rows); end

            ack <= acc;
            if (acc) case (addr[5:2])
                4'd0:    rdata <= {16'd0, div, 4'd0, peak, quad, ie, 1'b0};
                4'd1:    rdata <= {30'd0, done, st != IDLE};
                4'd2:    rdata <= base;
                4'd3:    rdata <= {16'd0, stride};
                4'd4:    rdata <= {4'd0, rows, 4'd0, width};
                4'd5:    rdata <= {22'd0, first};
                4'd6:    rdata <= {16'd0, op_show, op_pix};
                4'd7:    rdata <= {24'd0, rx};
                4'd8:    rdata <= frames;
                default: rdata <= 32'h504E_4C31;
            endcase
            if (wr) case (addr[5:2])
                4'd0: {div, peak, quad, ie} <= {wdata[15:8], wdata[3:1]};
                4'd1: if (wdata[1]) done <= 1'b0;
                4'd2: base   <= {wdata[31:3], 3'b000};
                4'd3: stride <= {wdata[15:3], 3'b000};
                4'd4: begin width <= {wdata[11:2], 2'b00}; rows <= wdata[27:16]; end
                4'd5: first  <= wdata[9:0];
                4'd6: {op_show, op_pix} <= wdata[15:0];
                4'd7: if (st == IDLE) begin man <= wdata[7:0]; keep <= wdata[8]; disp_cs_n <= 1'b0; hn <= '0; st <= MANUAL; end
                default: ;
            endcase
        end
    end
    wire unused = &{1'b0, active, disp_d_i[3:2], disp_d_i[0]};
    assign active = (st != IDLE);
endmodule

`default_nettype wire
