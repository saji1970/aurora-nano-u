// Aurora G1 rev 1: display controller. Reads a frame buffer from DRAM and
// sends it out as RGB565 on 16 lines, with sync signals and a pixel clock: for a
// display without a picture memory of its own, which wants every picture 60 times a
// second. Its pins are shared with the serial display port (g1r1_panel.sv).
//
//   0x00 CTRL    bit0 enable, bit2 vblank irq enable, bit3 pixels change when the pixel
//                clock rises (else when it falls), bit4 HSYNC, bit5 VSYNC, bit6 DE active low,
//                bit7 the pins belong to this display, not to the serial port
//   0x04 STATUS  bit0 vblank (write 1 to clear), bit1 FIFO underflow (write 1 to clear)
//   0x08 FBADDR  frame buffer address, 8-byte aligned; taken over at the next frame
//   0x0C STRIDE  bytes per line, multiple of 8
//   0x10 HTIM0   [11:0] active  [27:16] front porch
//   0x14 HTIM1   [11:0] sync    [27:16] back porch
//   0x18 VTIM0   [11:0] active  [27:16] front porch
//   0x1C VTIM1   [11:0] sync    [27:16] back porch
//   0x20 PIXDIV  clocks per pixel, minus 1; at least 1
//   0x24 FRAME   frames shown since enable
//   0x28 ID      "DSP2"
`default_nettype none

module g1r1_display #(
    parameter int FIFO_AW = 6                 // 64 words of 64 bits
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
    // pins
    output wire         on_pins,              // CTRL bit7
    output wire         pix_clk,
    output wire         pix_de,
    output wire         pix_hsync,
    output wire         pix_vsync,
    output logic [15:0] pix_rgb
);
    logic        en, ie, st_vb, st_uf;
    logic [31:0] fbaddr, frames;
    logic [15:0] stride;
    logic [11:0] ha, hf, hs, hb, va, vf, vs, vb;
    logic [7:0]  div;
    assign irq = ie && st_vb;
    logic [4:0]  pins;
    logic        pc, de_q, hs_q, vs_q;
    assign on_pins = pins[4];
    assign pix_clk = pc ^ pins[0]; assign pix_hsync = hs_q ^ pins[1]; assign pix_vsync = vs_q ^ pins[2]; assign pix_de = de_q ^ pins[3];

    logic ev_vblank, ev_underflow, ev_frame;

    // ------------------------------------------------ registers
    wire acc = req && !ack;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= '0; en <= 1'b0; pins <= '0; ie <= 1'b0; st_vb <= 1'b0; st_uf <= 1'b0;
            fbaddr <= '0; stride <= '0; frames <= '0; div <= 8'd1;
            {ha, hf, hs, hb, va, vf, vs, vb} <= '0;
        end else begin
            ack <= acc;
            if (ev_vblank)    st_vb <= 1'b1;
            if (ev_underflow) st_uf <= 1'b1;
            if (ev_frame)     frames <= frames + 32'd1;
            if (acc) begin
                case (addr[5:2])
                    4'd0:    rdata <= {24'd0, pins, ie, 1'b0, en};
                    4'd1:    rdata <= {30'd0, st_uf, st_vb};
                    4'd2:    rdata <= fbaddr;
                    4'd3:    rdata <= {16'd0, stride};
                    4'd4:    rdata <= {4'd0, hf, 4'd0, ha};
                    4'd5:    rdata <= {4'd0, hb, 4'd0, hs};
                    4'd6:    rdata <= {4'd0, vf, 4'd0, va};
                    4'd7:    rdata <= {4'd0, vb, 4'd0, vs};
                    4'd8:    rdata <= {24'd0, div};
                    4'd9:    rdata <= frames;
                    4'd10:   rdata <= 32'h4453_5032;
                    default: rdata <= '0;
                endcase
                if (we) case (addr[5:2])
                    4'd0: begin
                        {pins, ie} <= wdata[7:2]; en <= wdata[0];
                        if (!wdata[0]) frames <= '0;
                    end
                    4'd1: begin
                        if (wdata[0]) st_vb <= ev_vblank;
                        if (wdata[1]) st_uf <= ev_underflow;
                    end
                    4'd2: fbaddr <= {wdata[31:3], 3'b000};
                    4'd3: stride <= {wdata[15:3], 3'b000};
                    4'd4: begin ha <= wdata[11:0]; hf <= wdata[27:16]; end
                    4'd5: begin hs <= wdata[11:0]; hb <= wdata[27:16]; end
                    4'd6: begin va <= wdata[11:0]; vf <= wdata[27:16]; end
                    4'd7: begin vs <= wdata[11:0]; vb <= wdata[27:16]; end
                    4'd8: div <= wdata[7:0];
                    default: ;
                endcase
            end
        end
    end

    // ------------------------------------------------ timing
    // A frame is: active lines, front porch, sync, back porch. The fetcher
    // starts on the next frame at the beginning of the back porch.
    logic [7:0]  dcnt;
    logic [12:0] x, y;
    wire  [12:0] htot = 13'(ha) + 13'(hf) + 13'(hs) + 13'(hb);
    wire  [12:0] vtot = 13'(va) + 13'(vf) + 13'(vs) + 13'(vb);
    wire         tick = en && (dcnt == 8'd0);
    wire         xend = (x + 13'd1 == htot);
    wire         yend = (y + 13'd1 == vtot);
    wire         de   = (x < 13'(ha)) && (y < 13'(va));
    wire         start_fetch = tick && xend && (y + 13'd1 == 13'(va) + 13'(vf) + 13'(vs));

    assign ev_vblank = tick && xend && (y + 13'd1 == 13'(va));
    assign ev_frame  = ev_vblank;

    // ------------------------------------------------ line FIFO and unpacking
    logic [63:0]        fifo [0:(1<<FIFO_AW)-1];
    logic [FIFO_AW-1:0] wp, rp;
    logic [FIFO_AW:0]   cnt, resv;            // filled; filled + requested
    logic [1:0]         sub;                  // pixel inside the word
    wire  [63:0]        word = fifo[rp];
    wire  [15:0]        p16  = word[16*sub +: 16];
    wire                have = (cnt != '0);
    wire                last_in_word = (sub == 2'd3);
    wire                pop  = tick && de && have && (last_in_word || x + 13'd1 == 13'(ha));
    assign ev_underflow = tick && de && !have;

    // ------------------------------------------------ fetcher
    logic        fetching;
    logic [31:0] la, fa;                      // line start, fetch address
    logic [11:0] fy;
    logic [12:0] wleft;                       // 64-bit words left in the line
    wire  [12:0] wpl  = (13'(ha) + 13'd3) >> 2;
    wire         room = (resv != (FIFO_AW+1)'(1 << FIFO_AW));
    // Ask for at least a quarter of the FIFO in a row, not for a word each time
    // one is used up: the RAM is only fast in bursts.
    logic        filling;
    assign m_req  = en && fetching && room && filling;
    assign m_addr = fa;
    wire   issue  = m_req && m_gnt;

    // Reads still in flight when the display is switched off or restarts are
    // counted and thrown away.
    logic [FIFO_AW:0] flight, drop;
    wire push = m_rvalid && (drop == '0);

    always_ff @(posedge clk) begin
        if (!rst_n || !en) begin
            dcnt <= '0; x <= '0; y <= 13'(va) + 13'(vf); sub <= '0;
            wp <= '0; rp <= '0; cnt <= '0; resv <= '0; fetching <= 1'b0;
            la <= '0; fa <= '0; fy <= '0; wleft <= '0; filling <= 1'b0;
            pc <= 1'b0; de_q <= 1'b0; hs_q <= 1'b0; vs_q <= 1'b0; pix_rgb <= '0;
            if (!rst_n) begin flight <= '0; drop <= '0; end
            else begin
                flight <= flight - (FIFO_AW+1)'(m_rvalid);
                drop   <= flight - (FIFO_AW+1)'(m_rvalid);
            end
        end else begin
            // pixel clock enable
            dcnt <= (dcnt == 8'd0) ? div : dcnt - 8'd1;
            if (tick) pc <= 1'b0; else if (dcnt == (div + 8'd1) >> 1) pc <= 1'b1;
            if (tick) begin
                x <= xend ? '0 : x + 13'd1;
                if (xend) y <= yend ? '0 : y + 13'd1;
                de_q    <= de;
                hs_q    <= (x >= 13'(ha) + 13'(hf)) && (x < 13'(ha) + 13'(hf) + 13'(hs));
                vs_q    <= (y >= 13'(va) + 13'(vf)) && (y < 13'(va) + 13'(vf) + 13'(vs));
                pix_rgb <= (!de || !have) ? 16'd0 : p16;
                if (de) sub <= (last_in_word || x + 13'd1 == 13'(ha)) ? 2'd0 : sub + 2'd1;
            end

            if (!room) filling <= 1'b0;
            else if (resv <= (FIFO_AW+1)'(3 << (FIFO_AW-2))) filling <= 1'b1;

            flight <= flight + (FIFO_AW+1)'(issue) - (FIFO_AW+1)'(m_rvalid);
            if (m_rvalid && drop != '0) drop <= drop - 1'b1;

            if (start_fetch) begin
                // new frame: forget whatever an underflow left behind
                wp <= '0; rp <= '0; cnt <= '0; resv <= '0; sub <= '0;
                drop <= flight + (FIFO_AW+1)'(issue) - (FIFO_AW+1)'(m_rvalid);
                la <= fbaddr; fa <= fbaddr; fy <= '0; wleft <= wpl;
                fetching <= (ha != '0) && (va != '0);
            end else begin
                if (push) begin fifo[wp] <= m_rdata; wp <= wp + 1'b1; end
                if (pop)  rp <= rp + 1'b1;
                cnt  <= cnt  + (FIFO_AW+1)'(push)  - (FIFO_AW+1)'(pop);
                resv <= resv + (FIFO_AW+1)'(issue) - (FIFO_AW+1)'(pop);
                if (issue) begin
                    fa    <= fa + 32'd8;
                    wleft <= wleft - 13'd1;
                    if (wleft == 13'd1) begin
                        la <= la + 32'(stride); fa <= la + 32'(stride); wleft <= wpl;
                        fy <= fy + 12'd1;
                        if (fy + 12'd1 == va) fetching <= 1'b0;
                    end
                end
            end
        end
    end
endmodule

`default_nettype wire
