// Aurora G1 rev 1: port for a serial display that keeps the picture itself, over SPI
// or QSPI. A picture is only sent when it has changed, and the RAM is left alone in
// between. Which display it is, is a matter of software: commands, SPI mode, pixel
// format, closing bytes and the order of the lines are all registers. The first
// display is the JBD 0.13" micro-LED projector (sw/panel.h has its settings).
//
// On start the hardware selects the display, sends the header (up to 8 bytes), the
// pixels, read from an RGB565 picture in RAM and converted, and the closing bytes.
// Then, after a pause, it sends a second command (up to 4 bytes), if there is one: the
// JBD shows a picture only when told to. SCK stops while the RAM is slow, so a busy
// RAM delays a picture but cannot spoil it. Everything else (start-up commands,
// brightness, identity) is sent by software with the BYTE register.
//
//   0x00 CTRL    bit0 start a picture (write 1), bit1 irq enable, bit2 pixels and closing
//                bytes on four lines, bit3 grey = brightest of R, G, B instead of luminance,
//                [5:4] pixels: 0 = 4-bit grey, 1 = 8-bit grey, 2 = RGB565, 3 = RGB888,
//                bit6 other order: right pixel in the high half, low byte first, or B, G, R
//                [15:8] clocks per half SCK period, minus 1
//   0x04 STATUS  bit0 busy, bit1 picture sent (write 1 to clear)
//   0x08 ADDR    first row in RAM, 8-byte aligned
//   0x0C STRIDE  bytes per row in RAM, multiple of 8
//   0x10 SIZE    [11:0] width, multiple of 4   [27:16] rows
//   0x14 BUS     [0] CPHA, [1] CPOL, bit2 low bit first, bit3 direction signal on, [15:8] order of the four lines: two
//                bits for each of D0 to D3, the bit it carries; [23:16] clocks between two
//                commands, minus 1; [27:24] extra clocks from select to the first bit
//   0x18 HEAD0   header, bytes 0 to 3, byte 0 in [7:0]        0x28 HEAD1   bytes 4 to 7
//   0x1C BYTE    write: send [7:0]; bit8 keeps the display selected afterwards, bit9 = command
//                (D2 low), bit10 on four lines, bit11 lines released (the display answers on
//                them), bit12 the answer comes on D0 instead of D1.  read: what came back
//   0x20 FRAMES  pictures sent
//   0x24 ID      "PNL2"
//   0x2C HCTL    [3:0] header bytes, 0 to 8, [15:8] those on four lines, [23:16] commands
//   0x30 AFTER   second command, byte 0 in [7:0]
//   0x34 ACTL    [2:0] its bytes, 0 to 4, bit3 on four lines, [7:4] commands;
//                [9:8] closing bytes after the pixels, 0 to 3, [23:16] their value
//
// One line: D0 out, D1 in, D3 high, and D2 is the data/command line that many displays
// want: low for bytes marked as commands, else high. Line order 0xE4: D3 is the high bit.
//
// A level shifter between chip and display has to know which way D1 points. disp_dir tells
// it: high = the chip drives D1. It goes high while the byte before four lines is still
// going out, before the chip drives D1, and low one clock after the chip has let go.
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
    // display
    output wire         disp_sck,
    output logic        disp_cs_n,
    output logic [3:0]  disp_d_o,
    output logic [3:0]  disp_d_oe,
    input  wire  [3:0]  disp_d_i,
    output logic        disp_dir,
    output logic        disp_dir_en           // the board has a use for it (BUS bit 3)
);
    logic        ie, quad, peak, swap, done, cpol, cpha, lsb;
    logic [1:0]  fmt;
    logic [7:0]  div, map, gapn, rx;
    logic [3:0]  lead;
    logic [31:0] base, frames, after;
    logic [63:0] head;
    logic [3:0]  hlen, acmd;
    logic [7:0]  hquad, hcmd, cval;
    logic [2:0]  alen;
    logic [1:0]  clen;
    logic        aquad;
    logic [15:0] stride;
    logic [11:0] width, rows;
    assign irq = ie && done;

    // ------------------------------------------------ byte shifter
    // `b_load` hands over a byte while `b_ready`; the next one follows without a gap.
    // Modes 0 and 3: data changes while SCK is low, only the level at rest differs. Modes 1
    // and 2 are the same with SCK upside down.
    logic        b_load, b_quad, b_ready, b_dc, b_rel;
    logic [7:0]  b_raw;
    logic        sck, sh_act, sh_quad;
    logic [7:0]  sh;
    logic [2:0]  sh_n;                        // clocks of SCK left, minus 1
    logic [7:0]  dcnt;
    logic [3:0]  din;
    logic        in_d0;
    assign disp_sck = sck ^ cpol ^ cpha;
    always_ff @(posedge clk) din <= disp_d_i;

    function automatic logic [7:0] turn(input logic [7:0] b);
        for (int i = 0; i < 8; i++) turn[i] = b[7-i];
    endfunction
    function automatic logic [3:0] lines(input logic [3:0] n);        // a bit for each line
        for (int i = 0; i < 4; i++) lines[i] = n[map[2*i +: 2]];
    endfunction
    function automatic logic [3:0] unlines(input logic [3:0] d);
        unlines = '0;
        for (int i = 0; i < 4; i++) unlines[map[2*i +: 2]] = d[i];
    endfunction
    wire [7:0] b_data = lsb ? turn(b_raw) : b_raw;
    wire       half    = (dcnt == 8'd0);
    wire       sh_last = sh_act && half && sck && sh_n == 3'd0;      // end of the last high phase
    assign     b_ready = !sh_act || sh_last;
    // sampled at the end of the high phase: the display changes its answer after SCK falls
    wire [3:0] d_in = (div == 8'd0) ? disp_d_i : din;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            sh_act <= 1'b0; sh_quad <= 1'b0; sh <= '0; sh_n <= '0; dcnt <= '0; rx <= '0;
            sck <= 1'b1; disp_d_o <= 4'b1101; disp_d_oe <= 4'b1101;
        end else begin
            dcnt <= half ? div : dcnt - 8'd1;
            if (b_load && b_ready) begin
                sh_act <= 1'b1; sh_quad <= b_quad; sh_n <= b_quad ? 3'd1 : 3'd7;
                sck <= 1'b0; dcnt <= div;
                if (b_quad) begin disp_d_o <= lines(b_data[7:4]); disp_d_oe <= {4{!b_rel}}; sh <= {b_data[3:0], 4'd0}; end
                else begin disp_d_o <= {1'b1, b_dc, 1'b0, b_data[7]}; disp_d_oe <= {3'b110, !b_rel}; sh <= {b_data[6:0], 1'b0}; end
            end else if (sh_act && half) begin
                if (!sck) sck <= 1'b1;
                else if (sh_n == 3'd0) begin sh_act <= 1'b0; sck <= cpha; end
                else begin
                    sck <= 1'b0; sh_n <= sh_n - 3'd1;
                    if (sh_quad) disp_d_o <= lines(sh[7:4]); else disp_d_o[0] <= sh[7];
                    sh <= sh_quad ? sh << 4 : sh << 1;
                end
            end else if (!sh_act) sck <= cpha;
            if (sh_act && half && sck)
                rx <= sh_quad ? {rx[3:0], unlines(d_in)} : {rx[6:0], in_d0 ? d_in[0] : d_in[1]};
        end
    end

    // ------------------------------------------------ picture from RAM
    logic [63:0]        fifo [0:(1<<FIFO_AW)-1];
    logic [FIFO_AW-1:0] wp, rp;
    logic [FIFO_AW:0]   cnt, resv;            // filled; filled + requested
    logic               start, fetching, filling;
    logic [31:0]        la, fa;
    logic [11:0]        frow;
    logic [9:0]         wleft;                // words left in this row
    wire                room  = (resv != (FIFO_AW+1)'(1 << FIFO_AW));
    assign m_req  = fetching && room && filling;
    assign m_addr = fa;
    wire                issue = m_req && m_gnt;
    wire                pop;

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

    // ------------------------------------------------ pixels to bytes, one byte ahead
    function automatic logic [7:0] grey(input logic [15:0] p, input logic brightest);
        logic [7:0] r, g, b, m; logic [15:0] y;
        r = {p[15:11], p[15:13]}; g = {p[10:5], p[10:9]}; b = {p[4:0], p[4:2]};
        m = (r > g) ? r : g; if (b > m) m = b;
        y = 16'(r) * 16'd77 + 16'(g) * 16'd150 + 16'(b) * 16'd29;
        return brightest ? m : y[15:8];
    endfunction
    logic        pv, take;                    // the byte is there, the byte goes out
    logic [7:0]  pb, pn;
    logic [1:0]  sub, part;                   // pixel in the word, byte in the pixel
    wire  [63:0] word = fifo[rp];
    wire  [15:0] p0   = word[16*sub +: 16], p1 = word[16*{sub[1], 1'b1} +: 16];
    wire  [7:0]  g0   = grey(p0, peak), g1 = grey(p1, peak);
    wire         more = (part != ((fmt == 2'd3) ? 2'd2 : (fmt == 2'd2) ? 2'd1 : 2'd0));
    wire         fill = (cnt != '0) && (!pv || take);
    assign       pop  = fill && !more && (fmt == 2'd0 ? sub[1] : &sub);
    always_comb
        case (fmt)
            2'd0:    pn = swap ? {g1[7:4], g0[7:4]} : {g0[7:4], g1[7:4]};
            2'd1:    pn = g0;
            2'd2:    pn = (part[0] == swap) ? p0[15:8] : p0[7:0];
            default: pn = (part == 2'd1) ? {p0[10:5], p0[10:9]} : (part[1] == swap) ? {p0[15:11], p0[15:13]} : {p0[4:0], p0[4:2]};
        endcase
    always_ff @(posedge clk) begin
        if (!rst_n || start) begin pv <= 1'b0; sub <= '0; part <= '0; if (!rst_n) pb <= '0; end
        else begin
            if (take) pv <= 1'b0;
            if (fill) begin
                pv <= 1'b1; pb <= pn; part <= more ? part + 2'd1 : 2'd0;
                if (!more) sub <= sub + (fmt == 2'd0 ? 2'd2 : 2'd1);
            end
        end
    end
    // the FIFO holds whole rows, so the last byte is the one that empties it for good
    wire last_px = pv && cnt == '0 && resv == '0 && !fetching;

    // ------------------------------------------------ sequence
    typedef enum logic [2:0] {IDLE, LEAD, HEAD, PIXELS, CLOSE, AFTER, MANUAL, REST} state_t;
    state_t      st, nxt;
    logic [3:0]  n;                           // bytes handed over
    logic [7:0]  gap;
    logic        ending, keep;                // waiting for the last bit; stay selected afterwards
    logic        picture, second;             // sending a picture; its second command
    logic [12:0] man;
    always_comb begin
        b_load = 1'b0; b_quad = 1'b0; b_raw = 8'h00; b_dc = 1'b1; b_rel = 1'b0;
        if (!ending) case (st)
            HEAD:   begin b_load = (n != hlen); b_raw = head[8*n[2:0] +: 8]; b_quad = hquad[n[2:0]]; b_dc = !hcmd[n[2:0]]; end
            PIXELS: begin b_load = pv; b_raw = pb; b_quad = quad; end
            CLOSE:  begin b_load = 1'b1; b_raw = cval; b_quad = quad; end
            AFTER:  begin b_load = 1'b1; b_raw = after[8*n[1:0] +: 8]; b_quad = aquad; b_dc = !acmd[n[1:0]]; end
            MANUAL: begin b_load = 1'b1; b_raw = man[7:0]; b_dc = !man[9]; b_quad = man[10]; b_rel = man[11]; end
            default: ;
        endcase
        take = b_load && b_ready && st == PIXELS;
    end
    assign in_d0 = man[12];
    always_ff @(posedge clk) disp_dir <= rst_n && ((b_quad && !b_rel) || disp_d_oe[1]);

    wire acc = req && !ack;
    wire wr  = acc && we;
    assign start = wr && addr[5:2] == 4'd0 && wdata[0] && st == IDLE && width[11:2] != '0 && rows != '0;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            st <= IDLE; nxt <= IDLE; n <= '0; gap <= '0; ending <= 1'b0; keep <= 1'b0; {picture, second} <= '0; man <= '0; disp_cs_n <= 1'b1;
            ack <= 1'b0; rdata <= '0; {ie, quad, peak, swap, fmt, done} <= '0; div <= 8'd1;
            {cpol, cpha} <= 2'b11; lsb <= 1'b0; disp_dir_en <= 1'b0; map <= 8'hE4; gapn <= 8'd31; lead <= '0;
            head <= '0; hlen <= '0; hquad <= '0; hcmd <= '0; after <= '0; alen <= '0; aquad <= 1'b0; acmd <= '0; clen <= '0; cval <= '0;
            base <= '0; frames <= '0; stride <= '0; width <= '0; rows <= '0;
        end else begin
            if (b_load && b_ready) n <= n + 4'd1;
            if (ending) begin
                // one clock after the last bit, so that the clock is at rest
                if (!sh_act) begin ending <= 1'b0; gap <= gapn; st <= REST; if (!keep) disp_cs_n <= 1'b1; end
            end else case (st)
            IDLE:   ;
            LEAD:   begin gap <= gap - 8'd1; if (gap == '0) begin st <= nxt; n <= '0; end end
            HEAD:   if (n == hlen || (b_ready && n + 4'd1 == hlen)) begin st <= PIXELS; n <= '0; end
            PIXELS: begin
                n <= '0;
                if (take && last_px) begin if (clen == 2'd0) ending <= 1'b1; else st <= CLOSE; end
            end
            CLOSE:  if (b_ready && n[1:0] + 2'd1 == clen) ending <= 1'b1;
            AFTER:  if (b_ready && n[2:0] + 3'd1 == alen) ending <= 1'b1;
            MANUAL: if (b_ready) ending <= 1'b1;
            REST:   begin
                gap <= gap - 8'd1;
                if (gap == '0) begin
                    if (picture && alen != 3'd0 && !second) begin
                        second <= 1'b1; disp_cs_n <= 1'b0; gap <= {4'd0, lead}; nxt <= AFTER; st <= LEAD;
                    end else begin
                        st <= IDLE;
                        if (picture) begin done <= 1'b1; frames <= frames + 32'd1; picture <= 1'b0; end
                    end
                end
            end
            endcase

            ack <= acc;
            if (acc) case (addr[5:2])
                4'd0:    rdata <= {16'd0, div, 1'b0, swap, fmt, peak, quad, ie, 1'b0};
                4'd1:    rdata <= {30'd0, done, st != IDLE};
                4'd2:    rdata <= base;
                4'd3:    rdata <= {16'd0, stride};
                4'd4:    rdata <= {4'd0, rows, 4'd0, width};
                4'd5:    rdata <= {4'd0, lead, gapn, map, 4'd0, disp_dir_en, lsb, cpol, cpha};
                4'd6:    rdata <= head[31:0];
                4'd7:    rdata <= {24'd0, lsb ? turn(rx) : rx};
                4'd8:    rdata <= frames;
                4'd9:    rdata <= 32'h504E_4C32;
                4'd10:   rdata <= head[63:32];
                4'd11:   rdata <= {8'd0, hcmd, hquad, 4'd0, hlen};
                4'd12:   rdata <= after;
                4'd13:   rdata <= {8'd0, cval, 6'd0, clen, acmd, aquad, alen};
                default: rdata <= '0;
            endcase
            if (wr) case (addr[5:2])
                4'd0: {div, swap, fmt, peak, quad, ie} <= {wdata[15:8], wdata[6:1]};
                4'd1: if (wdata[1]) done <= 1'b0;
                4'd2: base   <= {wdata[31:3], 3'b000};
                4'd3: stride <= {wdata[15:3], 3'b000};
                4'd4: begin width <= {wdata[11:2], 2'b00}; rows <= wdata[27:16]; end
                4'd5: {lead, gapn, map, disp_dir_en, lsb, cpol, cpha} <= {wdata[27:8], wdata[3:0]};
                4'd6: head[31:0]  <= wdata;
                4'd7: if (st == IDLE) begin man <= wdata[12:0]; keep <= wdata[8]; end
                4'd10: head[63:32] <= wdata;
                4'd11: {hcmd, hquad, hlen} <= {wdata[23:8], wdata[3] ? 4'd8 : wdata[3:0]};
                4'd12: after <= wdata;
                4'd13: {cval, clen, acmd, aquad, alen} <= {wdata[23:16], wdata[9:3], wdata[2] ? 3'd4 : wdata[2:0]};
                default: ;
            endcase
            // a picture always ends unselected
            if (start || (wr && addr[5:2] == 4'd7 && st == IDLE)) begin
                st <= LEAD; gap <= {4'd0, lead}; disp_cs_n <= 1'b0;
                nxt <= start ? HEAD : MANUAL; picture <= start; second <= 1'b0; if (start) keep <= 1'b0;
            end
        end
    end
endmodule

`default_nettype wire
