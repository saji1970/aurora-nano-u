// Aurora G1 rev 1: image block. Takes a picture from RAM, shrinks it by 1, 2, 4
// or 8 (mean of each square) and writes it back, either as RGB565 or compressed
// as JPEG (baseline, 4:2:0, standard Huffman codes).
//
// It works on squares of 16 x 16 output pixels and fetches each one straight from
// the picture in RAM, so it needs no line memory and has no limit on the width
// other than the registers. Stages, each busy with a different part:
//
//   fetch -> unpack -> shrink -> colour -> squares (2) -> DCT rows -> (2) ->
//   DCT columns, quantiser -> blocks (2) -> Huffman -> bytes -> RAM
//
// About one clock per input pixel, or 1.8 per output pixel, whichever is slower.
//
//   0x00 CTRL    bit0 start (write 1), bit1 irq enable, bit2 JPEG, [5:4] shrink:
//                0..3 for 1, 2, 4, 8
//   0x04 STATUS  bit0 busy, bit1 done, bit2 JPEG was longer than LIMIT (write 1 to
//                clear bits 1 and 2)
//   0x08 SRC     picture, RGB565, 8-byte aligned
//   0x0C SSTRIDE bytes per row, multiple of 8
//   0x10 SIZE    [12:0] width, a multiple of 16 x shrink   [28:16] height, a multiple
//                of shrink. The last row is repeated when JPEG needs more
//   0x14 DST     output, 8-byte aligned
//   0x18 DSTRIDE RGB565 output: bytes per row; JPEG: LIMIT, room in bytes
//   0x1C LENGTH  bytes of JPEG data written. Software puts the header in front (it
//                holds the tables) and FF D9 behind
//   0x20 ID      "IMG1"
//   0x200..0x3FC quantiser, one word per coefficient in rows, luminance then
//                chrominance: 32768 / step, rounded
//
// Raw (Bayer) sensors: a stage for them goes between `unpack` and `shrink`.
`default_nettype none

// One-dimensional DCT of 8 lines of 8 values, one value per clock. Output comes
// transposed: twice in a row gives the two-dimensional DCT in its usual order.
module g1r1_dct8 #(
    parameter int IW = 8, OW = 13, SH = 9
) (
    input  wire                  clk,
    input  wire                  rst_n,
    input  wire                  start,       // while !busy
    output logic                 busy,
    output wire  [5:0]           raddr,       // {line, position}
    input  wire  signed [IW-1:0] rdata,       // one clock later
    output logic                 wen,
    output logic [5:0]           waddr,       // {frequency, line}
    output logic signed [OW-1:0] wdata,
    output logic                 last         // with the last wen
);
    // cos table x 8192, first four positions; the others follow by symmetry
    function automatic logic signed [13:0] c(input logic [2:0] k, input logic [1:0] i);
        logic [4:0] a; logic [4:0] m; logic n; logic signed [13:0] v;
        a = 5'(({2'd0, k} * {2'd0, i, 1'b1}));           // angle in units of pi/16, modulo 2 pi
        m = a[4] ? 5'(-a) : a;                           // cos(-x) = cos(x)
        n = m > 5'd8; if (n) m = 5'd16 - m;              // cos(pi - x) = -cos(x)
        case (m)
            5'd0: v = 14'sd4096; 5'd1: v = 14'sd4017; 5'd2: v = 14'sd3784; 5'd3: v = 14'sd3406;
            5'd4: v = 14'sd2896; 5'd5: v = 14'sd2276; 5'd6: v = 14'sd1567; 5'd7: v = 14'sd799; default: v = 14'sd0;
        endcase
        if (k == 3'd0) v = 14'sd2896;
        return n ? -v : v;
    endfunction

    logic               rd, r1, k_on;
    logic [5:0]         ra;
    logic [2:0]         ri1, rl1, k, kl;
    logic signed [IW-1:0] sh [0:7], h [0:7];
    assign raddr = ra;
    logic signed [IW:0] t [0:3];
    always_comb for (int i = 0; i < 4; i++) t[i] = k[0] ? (IW+1)'(h[i]) - (IW+1)'(h[7-i]) : (IW+1)'(h[i]) + (IW+1)'(h[7-i]);

    localparam int PW = IW + 1 + 14;
    logic signed [PW-1:0] p [0:3];
    logic signed [PW+1:0] s;
    logic [2:0]           v;
    logic [5:0]           a1, a2;
    wire signed [PW+1:0]  rounded = (s + (PW+2)'(1 <<< (SH-1))) >>> SH;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            busy <= 1'b0; rd <= 1'b0; r1 <= 1'b0; k_on <= 1'b0; ra <= '0; ri1 <= '0; rl1 <= '0; k <= '0; kl <= '0;
            v <= '0; wen <= 1'b0; last <= 1'b0; waddr <= '0; wdata <= '0; a1 <= '0; a2 <= '0;
        end else begin
            if (start && !busy) begin busy <= 1'b1; rd <= 1'b1; ra <= '0; end
            else if (rd) begin ra <= ra + 6'd1; if (ra == 6'd63) rd <= 1'b0; end
            r1 <= rd; {rl1, ri1} <= ra;
            if (k_on) begin k <= k + 3'd1; if (k == 3'd7) k_on <= 1'b0; end
            if (r1 && ri1 == 3'd7) begin k_on <= 1'b1; k <= '0; kl <= rl1; end
            v <= {v[1:0], k_on}; a1 <= {k, kl}; a2 <= a1;
            wen <= v[1]; waddr <= a2; wdata <= OW'(rounded);
            last <= v[1] && a2 == 6'd63;
            if (last) busy <= 1'b0;
        end
        if (r1) begin
            sh[ri1] <= rdata;
            if (ri1 == 3'd7) begin for (int i = 0; i < 7; i++) h[i] <= sh[i]; h[7] <= rdata; end
        end
        for (int i = 0; i < 4; i++) p[i] <= PW'(t[i]) * PW'(c(k, 2'(i)));
        s <= (PW+2)'(p[0]) + (PW+2)'(p[1]) + (PW+2)'(p[2]) + (PW+2)'(p[3]);
    end
endmodule

module g1r1_image (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [31:0] wdata,
    output logic        ack,
    output logic [31:0] rdata,
    output wire         irq,
    // memory port
    output wire         m_req,
    output wire  [31:0] m_addr,
    output wire         m_we,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt,
    input  wire         m_rvalid,
    input  wire  [63:0] m_rdata
);
    // ------------------------------------------------ registers
    logic        ie, jpeg, busy, done, over;
    logic [1:0]  sl;                          // log2 of the shrink factor
    logic [31:0] src, dst, dstride, length;
    logic [15:0] sstride;
    logic [12:0] width, height;
    logic [15:0] recip [0:127];
    assign irq = ie && done;
    wire acc   = req && !ack;
    wire wr    = acc && we;
    wire start = wr && addr[9:2] == 8'd0 && wdata[0] && !busy;
    logic finished, ev_over;

    // squares in a row, rows of squares (rounded up)
    wire [2:0]  sq  = 3'd4 + {1'b0, sl};      // log2 of the input pixels per square side
    wire [12:0] mcw = width >> sq;
    wire [12:0] mch = 13'((14'(height) + (14'd1 << sq) - 14'd1) >> sq);
    wire [6:0]  side = 7'd127 >> (3'd3 - {1'b0, sl});    // input pixels per side, minus 1

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= '0; {ie, jpeg, busy, done, over} <= '0; sl <= '0;
            {src, dst, dstride} <= '0; sstride <= '0; {width, height} <= '0;
        end else begin
            ack <= acc;
            if (finished) begin busy <= 1'b0; done <= 1'b1; end
            if (ev_over) over <= 1'b1;
            if (acc) begin
                case (addr[5:2])
                    4'd0:    rdata <= {26'd0, sl, 1'b0, jpeg, ie, 1'b0};
                    4'd1:    rdata <= {29'd0, over, done, busy};
                    4'd2:    rdata <= src;
                    4'd3:    rdata <= {16'd0, sstride};
                    4'd4:    rdata <= {3'd0, height, 3'd0, width};
                    4'd5:    rdata <= dst;
                    4'd6:    rdata <= dstride;
                    4'd7:    rdata <= length;
                    default: rdata <= 32'h494D_4731;
                endcase
                if (we && addr[9]) recip[addr[8:2]] <= wdata[15:0];
                if (we && !addr[9]) case (addr[5:2])
                    4'd0: begin
                        ie <= wdata[1];
                        if (!busy) begin
                            {sl, jpeg} <= {wdata[5:4], wdata[2]};
                            if (wdata[0]) begin busy <= 1'b1; over <= 1'b0; done <= 1'b0; end
                        end
                    end
                    4'd1: begin if (wdata[1]) done <= finished; if (wdata[2]) over <= ev_over; end
                    4'd2: src     <= {wdata[31:3], 3'b000};
                    4'd3: sstride <= {wdata[15:3], 3'b000};
                    4'd4: begin width <= {wdata[12:4], 4'd0}; height <= wdata[28:16]; end
                    4'd5: dst     <= {wdata[31:3], 3'b000};
                    4'd6: dstride <= {wdata[31:3], 3'b000};
                    default: ;
                endcase
            end
        end
    end

    // ------------------------------------------------ fetch: squares, rows, words
    logic        f_on;
    logic [12:0] f_mx, f_my, f_y;             // f_y: picture row
    logic [6:0]  f_r;                         // row in the square
    logic [4:0]  f_w;                         // word in the row
    logic [31:0] f_sq, f_row, f_a;            // first row of these squares; this row, at this square; address
    logic [31:0] f_sq0;                       // bytes from the start of the row to this square
    logic [12:0] f_sy;
    wire         f_lastw = (f_w == 5'(side >> 2));
    wire         f_lastr = (f_r == side);
    wire         f_lastx = (f_mx + 13'd1 == mcw);
    wire         f_end   = (f_y + 13'd1 >= height);       // stay on the last row
    wire [31:0]  row_n   = f_end ? f_row : f_row + 32'(sstride);
    wire [31:0]  sq_b    = 32'd32 << sl;                  // bytes to the next square

    logic [63:0] ff [0:15];
    logic [3:0]  ffw, ffr;
    logic [4:0]  ffn, ffres;
    logic        ffpop;
    wire         r_req = f_on && (ffres != 5'd16);
    logic        w_req;
    wire         r_go  = r_req && !w_req && m_gnt;

    always_ff @(posedge clk) begin
        if (m_rvalid) ff[ffw] <= m_rdata;
        if (!rst_n) begin
            f_on <= 1'b0; {f_mx, f_my, f_y, f_sy} <= '0; f_r <= '0; f_w <= '0; {f_sq, f_row, f_a} <= '0;
            {ffw, ffr} <= '0; {ffn, ffres} <= '0;
        end else begin
            if (m_rvalid) ffw <= ffw + 4'd1;
            if (ffpop)    ffr <= ffr + 4'd1;
            ffn   <= ffn + 5'(m_rvalid) - 5'(ffpop);
            ffres <= ffres + 5'(r_go) - 5'(ffpop);
            if (start) begin
                f_on <= (mcw != '0) && (height != '0);
                {f_mx, f_my, f_y, f_sy} <= '0; f_r <= '0; f_w <= '0; f_sq <= src; f_row <= src; f_a <= src;
            end else if (r_go) begin
                f_w <= f_w + 5'd1; f_a <= f_a + 32'd8;
                if (f_lastw) begin
                    f_w <= '0; f_r <= f_r + 7'd1; f_row <= row_n; f_a <= row_n;
                    if (!f_end) f_y <= f_y + 13'd1;
                    if (f_lastr) begin
                        // next square: to the right, or at the start of the row below
                        f_r <= '0;
                        if (f_lastx) begin
                            f_mx <= '0; f_my <= f_my + 13'd1; f_sy <= f_y + 13'd1; f_y <= f_y + 13'd1;
                            f_sq <= row_n - (f_sq0); f_row <= row_n - f_sq0; f_a <= row_n - f_sq0;
                            if (f_my + 13'd1 == mch) f_on <= 1'b0;
                        end else begin
                            f_mx <= f_mx + 13'd1; f_y <= f_sy;
                            f_sq <= f_sq + sq_b; f_row <= f_sq + sq_b; f_a <= f_sq + sq_b;
                        end
                    end
                end
            end
        end
    end
    always_ff @(posedge clk)
        if (!rst_n || start) f_sq0 <= '0;
        else if (r_go && f_lastw && f_lastr) f_sq0 <= f_lastx ? '0 : f_sq0 + sq_b;

    // ------------------------------------------------ unpack: one pixel per clock
    logic [1:0]  u_n;
    logic        p_ready;
    wire         p_go  = (ffn != '0) && p_ready;
    wire [15:0]  p565  = ff[ffr][16*u_n +: 16];
    wire [7:0]   p_r   = {p565[15:11], p565[15:13]};
    wire [7:0]   p_g   = {p565[10:5], p565[10:9]};
    wire [7:0]   p_b   = {p565[4:0], p565[4:2]};
    assign ffpop = p_go && u_n == 2'd3;
    always_ff @(posedge clk) if (!rst_n) u_n <= '0; else if (p_go) u_n <= u_n + 2'd1;

    // ------------------------------------------------ shrink
    logic [6:0]  px, py;                      // input position in the square
    logic [13:0] ar [0:15], ag [0:15], ab [0:15];
    wire  [3:0]  ox    = 4'(px >> sl), oy = 4'(py >> sl);
    wire  [2:0]  low   = 3'(8'd7 >> (2'd3 - sl));
    wire         newsq = ((px[2:0] & low) == '0) && ((py[2:0] & low) == '0);
    wire         whole = ((px[2:0] & low) == low) && ((py[2:0] & low) == low);
    wire  [13:0] sr = (newsq ? 14'd0 : ar[ox]) + 14'(p_r);
    wire  [13:0] sg = (newsq ? 14'd0 : ag[ox]) + 14'(p_g);
    wire  [13:0] sb = (newsq ? 14'd0 : ab[ox]) + 14'(p_b);
    wire  [14:0] hf = 15'((7'd1 << {sl, 1'b0}) >> 1);     // half, for rounding
    logic        o_v, o_last;
    logic [3:0]  o_x, o_y;
    logic [7:0]  o_r, o_g, o_b;
    always_ff @(posedge clk) begin
        if (p_go) begin ar[ox] <= sr; ag[ox] <= sg; ab[ox] <= sb; end
        if (!rst_n) begin px <= '0; py <= '0; o_v <= 1'b0; o_last <= 1'b0; end
        else begin
            o_v <= p_go && whole; o_last <= p_go && px == side && py == side;
            if (p_go) begin
                px <= (px == side) ? '0 : px + 7'd1;
                if (px == side) py <= (py == side) ? '0 : py + 7'd1;
            end
        end
        o_x <= ox; o_y <= oy;
        o_r <= 8'((15'(sr) + hf) >> {sl, 1'b0}); o_g <= 8'((15'(sg) + hf) >> {sl, 1'b0}); o_b <= 8'((15'(sb) + hf) >> {sl, 1'b0});
    end

    // ------------------------------------------------ RGB565 output
    logic [31:0] w_sq, w_row;                 // this square, this row of it
    logic [31:0] w_sq0;
    logic [12:0] w_mx, w_y, w_sy;
    logic [47:0] w_sh;
    wire  [12:0] oheight = height >> sl;
    wire  [15:0] o565    = {o_r[7:3], o_g[7:2], o_b[7:3]};
    wire         raw_wr  = o_v && !jpeg && o_x[1:0] == 2'd3 && (w_y < oheight);
    wire  [31:0] raw_a   = w_row + {27'd0, o_x[3:2], 3'd0};
    always_ff @(posedge clk) begin
        if (!rst_n || start) begin w_sq <= dst; w_row <= dst; w_sq0 <= '0; w_mx <= '0; w_y <= '0; w_sy <= '0; end
        else if (o_v) begin
            if (o_x == 4'd15) begin
                w_row <= w_row + dstride; w_y <= w_y + 13'd1;
                if (o_last) begin
                    if (w_mx + 13'd1 == mcw) begin
                        w_mx <= '0; w_sq0 <= '0; w_sy <= w_y + 13'd1;
                        w_sq <= w_row + dstride - w_sq0; w_row <= w_row + dstride - w_sq0;
                    end else begin
                        w_mx <= w_mx + 13'd1; w_sq0 <= w_sq0 + 32'd32; w_y <= w_sy;
                        w_sq <= w_sq + 32'd32; w_row <= w_sq + 32'd32;
                    end
                end
            end
        end
        if (o_v) w_sh <= {o565, w_sh[47:16]};
    end

    // ------------------------------------------------ colour: YCbCr, minus 128
    logic               y_v, y_last;
    logic [3:0]         y_x, y_y;
    logic signed [7:0]  y_l, y_cb, y_cr;
    wire signed [17:0]  cl  = 18'sd77 * $signed({10'd0, o_r}) + 18'sd150 * $signed({10'd0, o_g}) + 18'sd29 * $signed({10'd0, o_b}) + 18'sd128;
    wire signed [17:0]  ccb = 18'sd128 * $signed({10'd0, o_b}) - 18'sd43 * $signed({10'd0, o_r}) - 18'sd85 * $signed({10'd0, o_g}) + 18'sd127;
    wire signed [17:0]  ccr = 18'sd128 * $signed({10'd0, o_r}) - 18'sd107 * $signed({10'd0, o_g}) - 18'sd21 * $signed({10'd0, o_b}) + 18'sd127;
    always_ff @(posedge clk) begin
        y_v <= rst_n && o_v && jpeg; y_last <= rst_n && o_v && jpeg && o_last;
        y_x <= o_x; y_y <= o_y;
        y_l <= 8'(cl[15:8] - 8'd128); y_cb <= ccb[15:8]; y_cr <= ccr[15:8];
    end

    // squares of samples: 4 blocks Y, 1 block Cb, 1 block Cr
    logic signed [9:0]  acb [0:7], acr [0:7];
    logic               ab_w, ab_r;           // bank being written, read
    logic [1:0]         full;
    logic               free_bank;
    wire  [2:0]         cx = y_x[3:1];
    wire signed [9:0]   scb = ((y_x[0] || y_y[0]) ? acb[cx] : 10'sd1) + 10'(y_cb);
    wire signed [9:0]   scr = ((y_x[0] || y_y[0]) ? acr[cx] : 10'sd1) + 10'(y_cr);
    // Cb and Cr are written in the clocks after their last Y; the next square's
    // first chrominance comes much later
    logic               c_v, c_last;
    logic [5:0]         c_a;
    logic signed [7:0]  c_cb, c_cr;
    logic               d_v, d_last;
    logic [5:0]         d_a;
    logic signed [7:0]  d_cr;
    always_ff @(posedge clk) begin
        if (y_v) begin
            acb[cx] <= scb; acr[cx] <= scr;
        end
    end
    always_ff @(posedge clk) begin
        c_v <= rst_n && y_v && y_x[0] && y_y[0]; c_last <= rst_n && y_last;
        c_a <= {y_y[3:1], cx}; c_cb <= scb[9:2]; c_cr <= scr[9:2];
        d_v <= rst_n && c_v; d_last <= rst_n && c_last; d_a <= c_a; d_cr <= c_cr;
        if (!rst_n || start) begin ab_w <= 1'b0; full <= '0; end
        else begin
            if (d_last) begin full[ab_w] <= 1'b1; ab_w <= !ab_w; end
            if (free_bank) full[ab_r] <= 1'b0;
        end
    end
    // A square may start when its bank is free; `in_sq` covers the pixels on their way.
    logic in_sq;
    always_ff @(posedge clk)
        if (!rst_n || start) in_sq <= 1'b0;
        else if (d_last || (o_v && o_last && !jpeg)) in_sq <= 1'b0;
        else if (p_go && px == side && py == side) in_sq <= 1'b1;
    logic wf_room;
    assign p_ready = busy && !in_sq && (jpeg ? !full[ab_w] : wf_room);

    // ------------------------------------------------ DCT, rows
    logic [2:0]         b1, b2, b3;           // block 0..5 of the square in each stage
    logic               t_w, t_r, k_w, k_r;   // banks
    logic [1:0]         t_full, k_full;
    logic               run1, run2, st1, st2, we1, we2, l1, l2, k_free;
    logic [5:0]         ra1, ra2, wa1, wa2;
    logic signed [7:0]  rd1;
    logic signed [13:0] rd2, wd1;
    logic signed [14:0] wd2;
    assign st1 = !run1 && full[ab_r] && !free_bank && !t_full[t_w];
    // samples Y {bank, block, row, column}, samples Cb and Cr {bank, Cr, row, column}, half-done blocks
    logic signed [7:0]  rdy, rdc;
    logic               rd_c;
    always_ff @(posedge clk) rd_c <= b1[2];
    assign rd1 = rd_c ? rdc : rdy;
    g1r1_ram #(.AW(9), .DW(8)) u_smp (.clk, .we(y_v), .waddr({ab_w, y_y[3], y_x[3], y_y[2:0], y_x[2:0]}), .wdata(y_l),
        .raddr({ab_r, b1[1:0], ra1}), .rdata(rdy));
    g1r1_ram #(.AW(8), .DW(8)) u_smc (.clk, .we(c_v || d_v), .waddr(c_v ? {ab_w, 1'b0, c_a} : {ab_w, 1'b1, d_a}), .wdata(c_v ? c_cb : d_cr),
        .raddr({ab_r, b1[0], ra1}), .rdata(rdc));
    g1r1_ram #(.AW(7), .DW(14)) u_tmem (.clk, .we(we1), .waddr({t_w, wa1}), .wdata(wd1), .raddr({t_r, ra2}), .rdata(rd2));
    g1r1_dct8 #(.IW(8), .OW(14), .SH(9)) u_rows (.clk, .rst_n, .start(st1), .busy(run1), .raddr(ra1), .rdata(rd1),
        .wen(we1), .waddr(wa1), .wdata(wd1), .last(l1));                     // 4 fractional bits
    // ------------------------------------------------ DCT, columns
    logic q_last, q_v1;
    assign st2 = !run2 && t_full[t_r] && !k_full[k_w] && !(l2 || q_last || q_v1);
    g1r1_dct8 #(.IW(14), .OW(15), .SH(14)) u_cols (.clk, .rst_n, .start(st2), .busy(run2), .raddr(ra2), .rdata(rd2),
        .wen(we2), .waddr(wa2), .wdata(wd2), .last(l2));                     // 3 fractional bits
    // ------------------------------------------------ quantiser
    logic               q_s1, q_l1;
    logic [5:0]         q_a1;
    logic [29:0]        q_p;
    wire  [14:0]        q_abs = wd2[14] ? 15'(-wd2) : 15'(wd2);
    wire  [11:0]        q_m   = 12'((q_p + 30'(1 << 17)) >> 18);
    wire  [11:0]        q_c   = (q_a1 != '0 && q_m > 12'd1023) ? 12'd1023 : q_m;
    logic signed [11:0] kmem [0:127];
    always_ff @(posedge clk) begin
        q_v1 <= rst_n && we2; q_l1 <= rst_n && l2; q_a1 <= wa2; q_s1 <= wd2[14];
        q_p  <= 30'(q_abs) * 30'(recip[{b2[2], wa2}]);
        if (q_v1) kmem[{k_w, q_a1}] <= q_s1 ? -$signed(q_c) : $signed(q_c);
    end
    assign q_last = q_l1;
        assign free_bank = l1 && b1 == 3'd5;
    always_ff @(posedge clk) begin
        if (!rst_n || start) begin
            b1 <= '0; b2 <= '0; {ab_r, t_w, t_r, k_w, k_r} <= '0; t_full <= '0; k_full <= '0;
        end else begin
            if (l1) begin t_full[t_w] <= 1'b1; t_w <= !t_w; b1 <= (b1 == 3'd5) ? '0 : b1 + 3'd1; end
            if (free_bank) ab_r <= !ab_r;
            if (l2) begin t_full[t_r] <= 1'b0; t_r <= !t_r; end
            if (q_last) begin k_full[k_w] <= 1'b1; k_w <= !k_w; b2 <= (b2 == 3'd5) ? '0 : b2 + 3'd1; end
            if (k_free) begin k_full[k_r] <= 1'b0; k_r <= !k_r; end
        end
    end

    // ------------------------------------------------ Huffman: zigzag, runs, codes
    function automatic logic [5:0] zigzag(input logic [5:0] i);
        case (i)
            6'd0: return 6'd0;   6'd1: return 6'd1;   6'd2: return 6'd8;   6'd3: return 6'd16;  6'd4: return 6'd9;   6'd5: return 6'd2;   6'd6: return 6'd3;   6'd7: return 6'd10;
            6'd8: return 6'd17;  6'd9: return 6'd24;  6'd10: return 6'd32; 6'd11: return 6'd25; 6'd12: return 6'd18; 6'd13: return 6'd11; 6'd14: return 6'd4;  6'd15: return 6'd5;
            6'd16: return 6'd12; 6'd17: return 6'd19; 6'd18: return 6'd26; 6'd19: return 6'd33; 6'd20: return 6'd40; 6'd21: return 6'd48; 6'd22: return 6'd41; 6'd23: return 6'd34;
            6'd24: return 6'd27; 6'd25: return 6'd20; 6'd26: return 6'd13; 6'd27: return 6'd6;  6'd28: return 6'd7;  6'd29: return 6'd14; 6'd30: return 6'd21; 6'd31: return 6'd28;
            6'd32: return 6'd35; 6'd33: return 6'd42; 6'd34: return 6'd49; 6'd35: return 6'd56; 6'd36: return 6'd57; 6'd37: return 6'd50; 6'd38: return 6'd43; 6'd39: return 6'd36;
            6'd40: return 6'd29; 6'd41: return 6'd22; 6'd42: return 6'd15; 6'd43: return 6'd23; 6'd44: return 6'd30; 6'd45: return 6'd37; 6'd46: return 6'd44; 6'd47: return 6'd51;
            6'd48: return 6'd58; 6'd49: return 6'd59; 6'd50: return 6'd52; 6'd51: return 6'd45; 6'd52: return 6'd38; 6'd53: return 6'd31; 6'd54: return 6'd39; 6'd55: return 6'd46;
            6'd56: return 6'd53; 6'd57: return 6'd60; 6'd58: return 6'd61; 6'd59: return 6'd54; 6'd60: return 6'd47; 6'd61: return 6'd55; 6'd62: return 6'd62; default: return 6'd63;
        endcase
    endfunction

    // stage 1: the coefficient (for DC, the difference to the block before)
    logic [5:0]          zi;
    logic signed [11:0]  pred [0:2];
    wire  [1:0]          comp = b3[2] ? {b3[0], !b3[0]} : 2'd0;     // 0 Y, 1 Cb, 2 Cr
    wire signed [11:0]   kv   = kmem[{k_r, zigzag(zi)}];
    logic                h_v, h_dc, h_end, h_ch, h_fin;
    logic signed [12:0]  h_c;
    logic                h_ready;
    wire                 k_go = k_full[k_r] && (!h_v || h_ready);
    assign k_free = k_go && zi == 6'd63;
    logic [12:0]         e_mx, e_my;          // square counter
    wire                 e_last = (e_mx + 13'd1 == mcw) && (e_my + 13'd1 == mch);
    always_ff @(posedge clk) begin
        if (!rst_n || start) begin
            zi <= '0; b3 <= '0; h_v <= 1'b0; {h_dc, h_end, h_ch, h_fin} <= '0; h_c <= '0; e_mx <= '0; e_my <= '0;
            for (int i = 0; i < 3; i++) pred[i] <= '0;
        end else begin
            if (h_ready) h_v <= 1'b0;
            if (k_go) begin
                h_v <= 1'b1; h_dc <= (zi == '0); h_end <= (zi == 6'd63); h_ch <= b3[2];
                h_fin <= (zi == 6'd63) && b3 == 3'd5 && e_last;
                h_c <= (zi == '0) ? 13'(kv) - 13'(pred[comp]) : 13'(kv);
                if (zi == '0) pred[comp] <= kv;
                zi <= zi + 6'd1;
                if (zi == 6'd63) begin
                    b3 <= (b3 == 3'd5) ? '0 : b3 + 3'd1;
                    if (b3 == 3'd5) begin e_mx <= (e_mx + 13'd1 == mcw) ? '0 : e_mx + 13'd1; if (e_mx + 13'd1 == mcw) e_my <= e_my + 13'd1; end
                end
            end
        end
    end

    // stage 2: a code word
    logic [5:0]   run;
    wire  [11:0]  mag  = h_c[12] ? 12'(-h_c) : 12'(h_c);
    logic [3:0]   size;
    always_comb begin size = '0; for (int i = 0; i < 12; i++) if (mag[i]) size = 4'(i + 1); end
    wire  [11:0]  bits = (h_c[12] ? 12'(h_c - 13'sd1) : 12'(h_c)) & ~(12'hFFF << size);
    wire          zero = (h_c == '0);
    wire          zrl  = !h_dc && !zero && run > 6'd15;             // 16 zeros
    wire          eob  = !h_dc && zero && h_end;
    wire          emit = h_v && (h_dc || !zero || eob);
    wire  [7:0]   sym  = h_dc ? {4'd0, size} : zrl ? 8'hF0 : eob ? 8'h00 : {run[3:0], size};
    logic [4:0]   hl;
    logic [15:0]  hc;
    g1r1_jpeg_huff u_huff (.chroma(h_ch), .ac(!h_dc), .sym, .len(hl), .code(hc));
    logic         t_v, t_fin, t_ready;
    logic [4:0]   t_len;                      // up to 26 bits
    logic [25:0]  t_bits;
    wire  [3:0]   xl = (zrl || eob) ? 4'd0 : size;
    wire          t_take = !t_v || t_ready;
    assign h_ready = h_v && (!emit || (t_take && !zrl));
    always_ff @(posedge clk) begin
        if (!rst_n || start) begin run <= '0; t_v <= 1'b0; t_fin <= 1'b0; t_len <= '0; t_bits <= '0; end
        else begin
            if (t_ready) t_v <= 1'b0;
            if (h_v && emit && t_take) begin
                t_v <= 1'b1; t_len <= hl + 5'(xl); t_bits <= (26'(hc) << xl) | 26'(zrl || eob ? 12'd0 : bits);
                t_fin <= h_fin && !zrl;
            end
            if (h_v && !emit) run <= run + 6'd1;
            else if (h_v && t_take) run <= zrl ? run - 6'd16 : '0;
        end
    end
    // ------------------------------------------------ bytes, a zero after each FF
    logic [39:0]  bs;                         // left-aligned
    logic [5:0]   bn;
    logic         stuff, tail, tail2;
    logic         by_ready;
    wire          by_v  = stuff || bn >= 6'd8;
    wire  [7:0]   by    = stuff ? 8'h00 : bs[39:32];
    wire          eat   = by_v && by_ready && !stuff;
    wire  [5:0]   bn1   = eat ? bn - 6'd8 : bn;
    wire  [39:0]  bs1   = eat ? bs << 8 : bs;
    // the end: seven ones fill the last byte
    wire          add   = t_v || tail;
    wire  [4:0]   a_len = tail ? 5'd7 : t_len;
    wire  [25:0]  a_bit = tail ? 26'h7F : t_bits;
    wire          fits  = bn1 <= 6'd14;
    assign t_ready = t_v && fits && !tail;
    always_ff @(posedge clk) begin
        if (!rst_n || start) begin bs <= '0; bn <= '0; stuff <= 1'b0; tail <= 1'b0; tail2 <= 1'b0; end
        else begin
            bs <= bs1; bn <= bn1;
            if (add && fits) begin
                bs <= bs1 | ({14'd0, a_bit} << (6'd40 - bn1 - 6'(a_len))); bn <= bn1 + 6'(a_len);
                tail <= t_v && t_fin && !tail; if (tail) tail2 <= 1'b1;
            end
            if (by_v && by_ready) stuff <= !stuff && by == 8'hFF;
        end
    end

    // ------------------------------------------------ words to RAM
    logic [31:0] j_a;
    logic [63:0] j_w;
    logic [2:0]  j_n;
    logic        j_done;
    wire         j_full = (length >= dstride);
    wire         by_go  = by_v && by_ready;
    assign ev_over = by_go && j_full;
    wire         j_flush = tail2 && !by_v && !j_done;
    wire         j_wr   = (by_go && !j_full && j_n == 3'd7) || (j_flush && wf_room && j_n != '0);
    always_ff @(posedge clk) begin
        if (!rst_n || start) begin j_a <= dst; j_w <= '0; j_n <= '0; j_done <= 1'b0; length <= '0; end
        else begin
            if (by_go && !j_full) begin j_w[8*j_n +: 8] <= by; j_n <= j_n + 3'd1; length <= length + 32'd1; end
            if (j_wr) j_a <= j_a + 32'd8;
            if (j_flush && wf_room) j_done <= 1'b1;
        end
    end
    assign by_ready = wf_room;

    logic [103:0] wf [0:7];                   // address, byte enables, data
    logic [2:0]   wfw, wfr;
    logic [3:0]   wfn;
    assign wf_room = (wfn < 4'd5);            // a few pixels may be on their way
    wire          wf_push = raw_wr || j_wr;
    wire [63:0]   j_last  = {by, j_w[55:0]};
    assign w_req = (wfn != '0);
    wire          wf_pop  = w_req && m_gnt;
    always_ff @(posedge clk) begin
        if (wf_push) wf[wfw] <= raw_wr ? {raw_a, 8'hFF, o565, w_sh} :
                                j_flush ? {j_a, ~(8'hFF << j_n), j_w} : {j_a, 8'hFF, j_last};
        if (!rst_n) begin wfw <= '0; wfr <= '0; wfn <= '0; end
        else begin wfw <= wfw + 3'(wf_push); wfr <= wfr + 3'(wf_pop); wfn <= wfn + 4'(wf_push) - 4'(wf_pop); end
    end
    assign m_req   = w_req || r_req;
    assign m_we    = w_req;
    assign m_addr  = w_req ? wf[wfr][103:72] : f_a;
    assign m_be    = w_req ? wf[wfr][71:64] : 8'hFF;
    assign m_wdata = wf[wfr][63:0];

    // finished: everything fetched, through all stages, and written
    logic raw_end;
    always_ff @(posedge clk)
        if (!rst_n || start) raw_end <= 1'b0;
        else if (o_v && o_last && !jpeg && !f_on && ffres == '0) raw_end <= 1'b1;
    assign finished = busy && !w_req && (jpeg ? j_done : raw_end);
endmodule

`default_nettype wire
