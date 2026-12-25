// Aurora NPU2: the second-generation Aurora AI engine. It runs a whole
// convolutional network by itself from a command list in RAM, 64 INT8
// multiply-accumulates per clock, and gives the same bits as the TensorFlow Lite
// reference kernels.
//
// Why it is built this way: the chip's RAM moves about 2 bytes per clock, the
// engine wants 8 bytes of picture and 64 bytes of weights per clock. So the
// pictures between layers stay in 64 KB on the chip, and each weight is fetched
// once and used at every position of the picture. The next weights are fetched
// while the present ones are in use.
//
// Registers, 32 bit:
//   0x00 CTRL    bit0 start (write 1), bit1 interrupt enable
//   0x04 STATUS  bit0 busy, bit1 done, bit2 bad command (write 1 to clear bits 1, 2)
//   0x08 LIST    address of the command list, 64-byte aligned
//   0x0C CYCLES  clocks of the last run        0x10 ACTIVE  clocks in which the multipliers worked
//   0x14 ID      "NPU2"
//
// Picture memory: 8192 words of 8 bytes. A picture of C channels takes C/8 words
// per pixel (rounded up), pixel after pixel, row after row.
//
// A command is eight 64-bit words:
//   w0 [3:0]   0 end, 1 load, 2 store, 3 convolution, 4 depthwise convolution
//      [4]     load: RGB565 pixels become one word each, values less 128
//      [5]     round once (fully connected layers) instead of twice (convolutions)
//      [15:8]  smallest and [23:16] largest output value    [31:24] output zero point
//      [39:32] value around the picture (input zero point)
//      [42:40] kernel side k   [45:44] stride   [50:48] rows and [54:52] columns added above and left
//   w1 [8:0] input width  [24:16] input height  [40:32] output width  [56:48] output height
//   w2 [5:0] input words per pixel  [13:8] output groups of 8 channels
//      [28:16] address of the first kernel position (may be before the picture, modulo 8192)
//      [44:32] words per input row  [60:48] stride x words per pixel
//   w3 [12:0] stride x words per row  [28:16] output address  [44:32] output words per pixel
//   w4 [31:0] RAM address of the weights, or of the data for load and store
//   w5 [13:0] load, store: number of picture memory words
//
// Weights, per group of 8 output channels: 8 words {multiplier, bias}, one word
// with 8 right shifts, then for each kernel position and input word 8 words, one
// per output channel (depthwise: one word, one byte per channel). The bias has
// the input zero point worked in. k x k x words per pixel must not exceed 32.
`default_nettype none

module g1_npu2 #(
    parameter int RQ = 2                     // results scaled per clock: 1, 2, 4 or 8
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
    // memory port, protocol as in g1r1_mem_arb.sv
    output logic        m_req,
    output logic [31:0] m_addr,
    output logic        m_we,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt,
    input  wire         m_rvalid,
    input  wire  [63:0] m_rdata
);
    typedef enum logic [2:0] {S_IDLE, S_FETCH, S_DECODE, S_LOAD, S_STORE, S_CONV} state_t;
    state_t      st;
    logic        ie, done, bad;
    logic [31:0] list, cycles, active;
    logic [63:0] d [0:5];
    assign irq = ie && done;
    wire busy  = st != S_IDLE;
    wire acc_r = req && !ack;
    wire start = acc_r && we && addr[4:2] == 3'd0 && wdata[0] && !busy;

    // ------------------------------------------------ command fields
    wire        rgb   = d[0][4];
    wire        one   = d[0][5];
    wire        dw    = d[0][3:0] == 4'd4;
    wire signed [8:0] lo = 9'(signed'(d[0][15:8])), hi = 9'(signed'(d[0][23:16])), zpo = 9'(signed'(d[0][31:24]));
    wire [7:0]  pad   = d[0][39:32];
    wire [2:0]  k     = d[0][42:40];
    wire [1:0]  s     = d[0][45:44];
    wire signed [10:0] pt = 11'(d[0][50:48]), pl = 11'(d[0][54:52]);
    wire signed [10:0] wi = 11'(d[1][8:0]),   hi_rows = 11'(d[1][24:16]);
    wire [8:0]  wo    = d[1][40:32], ho = d[1][56:48];
    wire [5:0]  gi    = d[2][5:0],   tiles = d[2][13:8];
    wire [12:0] src   = d[2][28:16], rs = d[2][44:32], sx = d[2][60:48];
    wire [12:0] sy    = d[3][12:0],  dst = d[3][28:16], go = d[3][44:32];
    wire [31:0] ram   = d[4][31:0];
    wire [13:0] count = d[5][13:0];

    // ------------------------------------------------ picture memory
    logic        f_ren, f_wen;
    logic [12:0] f_raddr, f_waddr;
    logic [63:0] f_wdata;
    wire         f_rgnt;
    wire  [63:0] f_rdata;
    g1_npu2_fmem u_fmem (.clk, .ren(f_ren), .raddr(f_raddr), .rgnt(f_rgnt), .rdata(f_rdata),
                         .wen(f_wen), .waddr(f_waddr), .wdata(f_wdata));

    // ------------------------------------------------ RAM requests: commands, load, store, weights
    logic [31:0] ra;                          // next RAM address
    logic [13:0] rn;                          // requests still to make
    logic        conv_done;
    wire         taken = m_req && m_gnt;
    assign m_be = 8'hFF;

    // ------------------------------------------------ load: small buffer, then picture memory
    logic [63:0] lf [0:7];
    logic [2:0]  lw, lr;
    logic [3:0]  ln, lout;                    // words in the buffer; words asked for and not yet written
    logic [1:0]  lp;                          // pixel in the RGB565 word
    logic [13:0] left;                        // picture memory words still to write or read
    logic [12:0] fa;
    wire  [15:0] px    = lf[lr][16*lp +: 16];
    wire         l_wr  = st == S_LOAD && ln != 4'd0 && left != 14'd0;
    wire         l_pop = l_wr && (!rgb || lp == 2'd3 || left == 14'd1);
    wire  [63:0] l_dat = rgb ? {40'd0, {px[4:0], px[4:2]} ^ 8'h80, {px[10:5], px[10:9]} ^ 8'h80, {px[15:11], px[15:13]} ^ 8'h80} : lf[lr];

    // ------------------------------------------------ store: read, hold, write
    logic        s_rd, s_full;
    logic [63:0] s_dat;
    wire         s_ren = st == S_STORE && left != 14'd0 && !s_rd && !s_full;
    assign m_wdata = s_dat;

    // ------------------------------------------------ weights: two halves of 32 entries, each entry 8 words
    logic [1:0]  full;
    logic        rh;                          // half being filled
    logic [5:0]  wt, wq;                      // groups received, groups asked for
    logic        w_busy;                      // the group in rh has been asked for
    logic [3:0]  wp;                          // parameter word 0..8, 9 = weights
    logic [2:0]  wl;                          // word in the entry
    logic [4:0]  we_a;
    logic [63:0] asm_q [0:6];
    logic [31:0] bias [0:1][0:7];
    logic [30:0] mult [0:1][0:7];
    logic [4:0]  shr  [0:1][0:7];
    wire  [5:0]  entries = 6'(6'(k) * 6'(k)) * (dw ? 6'd1 : gi);
    wire  [13:0] beats   = 14'd9 + (dw ? 14'(entries) : {5'd0, entries, 3'd0});
    wire         w_in    = st == S_CONV && m_rvalid;
    wire         wb_wr   = w_in && wp == 4'd9 && (dw || wl == 3'd7);
    wire         w_end   = wb_wr && 6'(we_a) + 6'd1 == entries;
    wire  [63:0] wb_q [0:7];
    logic        i_go, i_h;
    logic [4:0]  i_e;
    for (genvar o = 0; o < 8; o++) begin : g_wb
        wire [63:0] din;
        if (o == 7) assign din = m_rdata;
        else if (o == 0) assign din = dw ? m_rdata : asm_q[0];
        else assign din = asm_q[o];
        wire en = wb_wr ? (!dw || o == 0) : (i_go && (!dw || o == 0));
        g1_npu2_ram #(.AW(6)) u (.clk, .en, .we(wb_wr), .addr(wb_wr ? {rh, we_a} : {i_h, i_e}), .din, .dout(wb_q[o]));
    end

    // ------------------------------------------------ issue: one kernel position and input word per clock
    logic        run;
    logic [5:0]  t, g;
    logic [8:0]  x, y;
    logic [2:0]  kx, ky;
    logic signed [10:0] x0, y0;
    logic [12:0] a_y, a_x, a_k, a_c, a, oa, a_t;
    logic [1:0]  credit;
    wire last_g = dw || g + 6'd1 == gi;
    wire last_kx = kx + 3'd1 == k, last_ky = ky + 3'd1 == k;
    wire last_x = x + 9'd1 == wo, last_y = y + 9'd1 == ho;
    wire last_e = last_g && last_kx && last_ky;
    wire signed [10:0] xx = x0 + 11'(kx), yy = y0 + 11'(ky);
    wire in_pic = xx >= 0 && xx < wi && yy >= 0 && yy < hi_rows;
    wire want   = run && full[t[0]] && !wb_wr && (!last_e || credit != 2'd0);
    assign i_go = want && (!in_pic || f_rgnt);
    assign i_h  = t[0];
    wire [12:0] src_n = a_t + 13'd1;

    // ------------------------------------------------ multiply and add
    // p1: memories answer; pm: their data in registers, multiply and add; p2: accumulate
    logic        p1_v, p1_first, p1_last, p1_pad, p1_h, p1_end, pm_v, pm_first, pm_last, pm_h, pm_end, p2_v, p2_first, p2_last, p2_h, p2_end;
    logic [12:0] p1_oa, pm_oa, p2_oa;
    logic [63:0] xv, wv [0:7];
    logic signed [18:0] sum [0:7], tree [0:7];
    always_comb
        for (int o = 0; o < 8; o++) begin
            tree[o] = '0;
            for (int j = 0; j < 8; j++) begin
                logic signed [7:0] w;
                // depthwise: only the diagonal works; the other multipliers get zeros
                w = dw ? (o == j ? wv[0][8*j +: 8] : 8'd0) : wv[o][8*j +: 8];
                tree[o] = tree[o] + 19'(16'(w * signed'(xv[8*j +: 8])));
            end
        end
    logic signed [31:0] acc [0:7], acc_n [0:7];
    always_comb for (int o = 0; o < 8; o++) acc_n[o] = (p2_first ? signed'(bias[p2_h][o]) : acc[o]) + 32'(sum[o]);

    // ------------------------------------------------ results waiting for scaling
    logic signed [31:0] rf [0:1][0:7];
    logic [12:0] rf_a [0:1];
    logic        rf_h [0:1], rf_end [0:1];
    logic        rfw, rfr;
    logic [1:0]  rfn;
    logic [2:0]  ri;
    wire         r_go   = rfn != 2'd0;
    wire         r_last = 4'(ri) + 4'(RQ) == 4'd8;
    wire         r_pop  = r_go && r_last;

    // scaling as in TensorFlow Lite: value x multiplier / 2^31, rounded, then a
    // rounding shift (halves away from zero), zero point, limits. TensorFlow Lite
    // rounds only once, halves up, in fully connected layers: `one`
    logic        v1, v2, v3, v4, e1, e2, e3, e4, h1, h2, h3, h4, z1, z2, z3, z4;     // e last part of a word, z last word of a group
    logic [2:0]  c1, c2, c3;
    logic [12:0] o1, o2, o3, o4;
    logic [63:0] res;
    wire  [7:0]  lane [0:RQ-1];
    for (genvar l = 0; l < RQ; l++) begin : g_rq
        logic signed [31:0] ra1, q3;
        logic signed [31:0] rm1;
        logic [4:0]         rs1, rs2, rs3;
        logic signed [63:0] rp2;
        wire  [2:0]         ch = ri + 3'(l);
        logic signed [31:0] sh, frac_mask;
        logic signed [32:0] v;
        logic               up;
        assign lane[l] = v[7:0];
        always_comb begin
            frac_mask = (32'sd1 <<< rs3) - 32'sd1;
            up = one ? |(q3 & (frac_mask ^ (frac_mask >>> 1))) : (q3 & frac_mask) > ((frac_mask >>> 1) + 32'(q3[31]));
            sh = q3 >>> rs3; sh = sh + signed'({31'd0, up});
            v  = 33'(sh) + 33'(zpo);
            if (v < 33'(lo)) v = 33'(lo); else if (v > 33'(hi)) v = 33'(hi);
        end
        always_ff @(posedge clk) begin
            if (r_go) begin ra1 <= rf[rfr][ch]; rm1 <= {1'b0, mult[rf_h[rfr]][ch]}; rs1 <= shr[rf_h[rfr]][ch]; end
            if (v1) begin rp2 <= ra1 * rm1; rs2 <= rs1; end
            if (v2) begin q3 <= 32'((rp2 + (one ? 64'sd0 : 64'sh4000_0000)) >>> 31); rs3 <= rs2; end
        end
    end
    wire r_wr      = v4 && e4;                // a finished word goes to the picture memory
    wire release_h = r_wr && z4;              // a group is finished, its weights are not needed any more

    always_comb begin
        f_ren = 1'b0; f_raddr = a;
        if (st == S_STORE) begin f_ren = s_ren; f_raddr = fa; end
        else f_ren = want && in_pic;
        f_wen = l_wr || r_wr; f_waddr = l_wr ? fa : o4; f_wdata = l_wr ? l_dat : res;
        m_we = 1'b0; m_addr = ra;
        case (st)
            S_FETCH: m_req = rn != 14'd0;
            S_LOAD:  m_req = rn != 14'd0 && lout != 4'd8;
            S_STORE: begin m_req = s_full; m_we = 1'b1; end
            S_CONV:  m_req = w_busy && rn != 14'd0;
            default: m_req = 1'b0;
        endcase
    end

    logic [2:0] fb;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            st <= S_IDLE; {ie, done, bad} <= '0; list <= '0; cycles <= '0; active <= '0; ack <= 1'b0; rdata <= '0;
            ra <= '0; rn <= '0; fb <= '0; {lw, lr, ln, lout, lp} <= '0; left <= '0; fa <= '0; {s_rd, s_full} <= '0; s_dat <= '0;
            full <= '0; {rh, wt, wq, w_busy, wp, wl, we_a} <= '0;
            run <= 1'b0; {t, g, x, y, kx, ky} <= '0; x0 <= '0; y0 <= '0; {a_y, a_x, a_k, a_c, a, oa, a_t} <= '0; credit <= 2'd2; i_e <= '0;
            {p1_v, pm_v, p2_v, v1, v2, v3, v4} <= '0; {rfw, rfr, rfn, ri} <= '0; conv_done <= 1'b0;
        end else begin
            // -------------------------------- registers
            ack <= acc_r;
            if (acc_r) begin
                case (addr[4:2])
                    3'd0: rdata <= {30'd0, ie, 1'b0};
                    3'd1: rdata <= {29'd0, bad, done, busy};
                    3'd2: rdata <= list;
                    3'd3: rdata <= cycles;
                    3'd4: rdata <= active;
                    default: rdata <= 32'h4E50_5532;
                endcase
                if (we) case (addr[4:2])
                    3'd0: ie <= wdata[1];
                    3'd1: begin if (wdata[1]) done <= 1'b0; if (wdata[2]) bad <= 1'b0; end
                    3'd2: if (!busy) list <= {wdata[31:6], 6'd0};
                    default: ;
                endcase
            end
            if (busy) cycles <= cycles + 32'd1;
            if (i_go) active <= active + 32'd1;
            if (taken) begin ra <= ra + 32'd8; rn <= rn - 14'd1; end
            conv_done <= 1'b0;

            // -------------------------------- command sequence
            case (st)
            S_IDLE: if (start) begin
                st <= S_FETCH; ra <= list; rn <= 14'd8; fb <= '0; cycles <= '0; active <= '0; done <= 1'b0; bad <= 1'b0;
            end
            S_FETCH: if (m_rvalid) begin
                if (fb < 3'd6) d[fb] <= m_rdata;
                fb <= fb + 3'd1;
                if (fb == 3'd7) st <= S_DECODE;
            end
            S_DECODE: begin
                ra <= ram; left <= count; fa <= src; lp <= '0; rn <= '0;
                case (d[0][3:0])
                    4'd0: begin st <= S_IDLE; done <= 1'b1; end
                    4'd1: begin st <= S_LOAD; rn <= rgb ? (count + 14'd3) >> 2 : count; {lw, lr, ln, lout} <= '0; end
                    4'd2: begin st <= S_STORE; fa <= src; end
                    4'd3, 4'd4: begin
                        st <= S_CONV; full <= '0; {rh, wt, wq, w_busy, wp, wl, we_a} <= '0;
                        run <= 1'b1; {t, g, x, y, kx, ky, i_e} <= '0; x0 <= -pl; y0 <= -pt; credit <= 2'd2;
                        a_t <= src; a_y <= src; a_x <= src; a_k <= src; a_c <= src; a <= src; oa <= dst;
                    end
                    default: begin st <= S_IDLE; done <= 1'b1; bad <= 1'b1; end
                endcase
            end
            S_LOAD: begin
                if (m_rvalid) begin lf[lw] <= m_rdata; lw <= lw + 3'd1; end
                ln   <= ln + 4'(m_rvalid) - 4'(l_pop);
                lout <= lout + 4'(taken) - 4'(l_pop);
                if (l_wr) begin fa <= fa + 13'd1; left <= left - 14'd1; lp <= lp + 2'd1; end
                if (l_pop) lr <= lr + 3'd1;
                if (left == 14'd0) begin st <= S_FETCH; end
            end
            S_STORE: begin
                s_rd <= s_ren;
                if (s_ren) begin fa <= fa + 13'd1; left <= left - 14'd1; end
                if (s_rd) begin s_dat <= f_rdata; s_full <= 1'b1; end
                if (taken) s_full <= 1'b0;
                if (left == 14'd0 && !s_rd && !s_full) st <= S_FETCH;
            end
            S_CONV: if (conv_done) st <= S_FETCH;
            default: st <= S_IDLE;
            endcase
            // the next command
            if ((st == S_LOAD && left == 14'd0) || (st == S_STORE && left == 14'd0 && !s_rd && !s_full) || (st == S_CONV && conv_done)) begin
                list <= list + 32'd64; ra <= list + 32'd64; rn <= 14'd8; fb <= '0;
            end

            // -------------------------------- weights
            if (st == S_CONV) begin
                if (!w_busy && wq != tiles && !full[rh] && !conv_done) begin w_busy <= 1'b1; rn <= beats; wq <= wq + 6'd1; end
                if (w_in) begin
                    if (wp != 4'd9) wp <= wp + 4'd1;
                    if (wp < 4'd8) begin bias[rh][wp[2:0]] <= m_rdata[31:0]; mult[rh][wp[2:0]] <= m_rdata[62:32]; end
                    if (wp == 4'd8) for (int i = 0; i < 8; i++) shr[rh][i] <= m_rdata[8*i +: 5];
                    if (wp == 4'd9 && !dw) begin wl <= wl + 3'd1; if (wl != 3'd7) asm_q[wl] <= m_rdata; end
                    if (wb_wr) we_a <= we_a + 5'd1;
                    if (w_end) begin we_a <= '0; wl <= '0; wp <= '0; rh <= !rh; w_busy <= 1'b0; full[rh] <= 1'b1; end
                end
                if (release_h) full[h4] <= 1'b0;
            end

            // -------------------------------- issue
            if (i_go) begin
                i_e <= last_e ? 5'd0 : i_e + 5'd1;
                g   <= last_g ? 6'd0 : g + 6'd1;
                a   <= a + 13'd1;
                if (last_g) begin
                    kx <= kx + 3'd1; a_c <= a_c + 13'(gi); a <= a_c + 13'(gi);
                    if (last_kx) begin
                        kx <= '0; ky <= ky + 3'd1; a_k <= a_k + rs; a_c <= a_k + rs; a <= a_k + rs;
                        if (last_ky) begin
                            ky <= '0; x <= x + 9'd1; x0 <= x0 + 11'(s); oa <= oa + go;
                            a_x <= a_x + sx; a_k <= a_x + sx; a_c <= a_x + sx; a <= a_x + sx;
                            if (last_x) begin
                                x <= '0; x0 <= -pl; y <= y + 9'd1; y0 <= y0 + 11'(s);
                                a_y <= a_y + sy; a_x <= a_y + sy; a_k <= a_y + sy; a_c <= a_y + sy; a <= a_y + sy;
                                if (last_y) begin
                                    y <= '0; y0 <= -pt; t <= t + 6'd1; oa <= dst + 13'(t) + 13'd1;
                                    if (dw) begin a_t <= src_n; a_y <= src_n; a_x <= src_n; a_k <= src_n; a_c <= src_n; a <= src_n; end
                                    else begin a_y <= a_t; a_x <= a_t; a_k <= a_t; a_c <= a_t; a <= a_t; end
                                    if (t + 6'd1 == tiles) run <= 1'b0;
                                end
                            end
                        end
                    end
                end
            end
            credit <= credit - 2'(i_go && last_e) + 2'(r_pop);

            p1_v <= i_go;
            pm_v <= p1_v;
            p2_v <= pm_v;
            {v1, v2, v3, v4} <= {r_go, v1, v2, v3};

            // -------------------------------- results
            if (p2_v && p2_last) rfw <= !rfw;
            if (r_go) ri <= ri + 3'(RQ);
            if (r_pop) rfr <= !rfr;
            rfn <= rfn + 2'(p2_v && p2_last) - 2'(r_pop);
            if (release_h && wt + 6'd1 == tiles) conv_done <= 1'b1;
            if (release_h) wt <= wt + 6'd1;
        end
        // no reset needed
        if (i_go) begin
            p1_first <= i_e == 5'd0; p1_last <= last_e; p1_pad <= !in_pic; p1_h <= t[0]; p1_oa <= oa;
            p1_end <= last_e && last_x && last_y;
        end
        if (p1_v) begin
            pm_first <= p1_first; pm_last <= p1_last; pm_h <= p1_h; pm_oa <= p1_oa; pm_end <= p1_end;
            xv <= p1_pad ? {8{pad}} : f_rdata;
            for (int o = 0; o < 8; o++) if (!dw || o == 0) wv[o] <= wb_q[o];
        end
        if (pm_v) begin
            p2_first <= pm_first; p2_last <= pm_last; p2_h <= pm_h; p2_oa <= pm_oa; p2_end <= pm_end;
            for (int o = 0; o < 8; o++) sum[o] <= tree[o];
        end
        if (p2_v) begin
            for (int o = 0; o < 8; o++) acc[o] <= acc_n[o];
            if (p2_last) begin
                for (int o = 0; o < 8; o++) rf[rfw][o] <= acc_n[o];
                rf_a[rfw] <= p2_oa; rf_h[rfw] <= p2_h; rf_end[rfw] <= p2_end;
            end
        end
        if (v3) for (int l = 0; l < RQ; l++) res[8*(c3 + 3'(l)) +: 8] <= lane[l];
        {e1, h1, z1, c1, o1} <= {r_last, rf_h[rfr], rf_end[rfr], ri, rf_a[rfr]};
        {e2, h2, z2, c2, o2} <= {e1, h1, z1, c1, o1};
        {e3, h3, z3, c3, o3} <= {e2, h2, z2, c2, o2};
        {e4, h4, z4, o4}     <= {e3, h3, z3, o3};
    end
endmodule

`default_nettype wire
