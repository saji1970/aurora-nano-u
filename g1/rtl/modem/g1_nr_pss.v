// 5G NR PSS detector (3GPP TS 38.211, 7.4.2.2): finds a cell in the sample stream.
//
//   in  : complex baseband at 7.68 Msps, 12-bit I/Q, one strobe per sample
//   1.  15-tap half-band filter, decimate by 2 -> 3.84 Msps (128-point PSS at 30 kHz SCS)
//   2.  correlate the last 128 samples with the three PSS sequences. The references are
//       1-bit (signs only), so the correlator is adders, no multipliers.
//   3.  each correlation is split in two 64-sample halves, A and B, combined as
//       |A|^2 + |B|^2. That tolerates carrier offset; the angle between A and B measures it.
//   4.  a peak is reported when the metric is above THRESH x signal energy and nothing
//       larger arrives within 64 decimated samples.
//
// One adder tree is shared by all three sequences: 32 taps per clock, 12 clocks per
// decimated sample, so the clock must be at least 6.5 x the input sample rate.
`default_nettype none

module g1_nr_pss (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               start,        // begin (or restart) a search
    input  wire               iq_valid,
    input  wire signed [11:0] iq_i,
    input  wire signed [11:0] iq_q,
    input  wire        [31:0] iq_count,     // running index of this input sample
    input  wire        [7:0]  thresh,       // metric / energy ratio

    output reg                searching,
    output reg                found,        // sticky until the next start
    output reg         [1:0]  nid2,
    output reg         [31:0] pos,          // iq_count at the peak
    output reg         [41:0] metric,
    output reg  signed [19:0] a_i, a_q, b_i, b_q
);
    `include "g1_nr_pss_ref.vh"

    // ------------------------------------------------ half-band filter, decimate by 2
    // h = {-5, 0, 20, 0, -53, 0, 166, 256, 166, 0, -53, 0, 20, 0, -5} / 512
    reg signed [11:0] zi [0:14];
    reg signed [11:0] zq [0:14];
    reg        phase;
    reg        filt_go;
    reg [31:0] filt_cnt;
    integer k;
    always @(posedge clk) begin
        filt_go <= 1'b0;
        if (!rst_n) phase <= 1'b0;
        else if (iq_valid) begin
            for (k = 14; k > 0; k = k - 1) begin zi[k] <= zi[k-1]; zq[k] <= zq[k-1]; end
            zi[0] <= iq_i; zq[0] <= iq_q;
            phase    <= ~phase;
            filt_go  <= phase;
            filt_cnt <= iq_count;
        end
    end

    function signed [11:0] halfband;
        input signed [11:0] x0, x2, x4, x6, x7, x8, x10, x12, x14;
        reg signed [23:0] s;
        begin
            s = 256 * x7 + 166 * (x6 + x8) - 53 * (x4 + x10) + 20 * (x2 + x12) - 5 * (x0 + x14) + 256;
            s = s >>> 9;
            halfband = (s > 2047) ? 12'sd2047 : (s < -2048) ? -12'sd2048 : s[11:0];
        end
    endfunction

    reg signed [11:0] di, dq;
    reg        dec_valid;
    reg [31:0] dec_cnt;
    always @(posedge clk) begin
        dec_valid <= rst_n && filt_go;
        if (filt_go) begin
            di <= halfband(zi[0], zi[2], zi[4], zi[6], zi[7], zi[8], zi[10], zi[12], zi[14]);
            dq <= halfband(zq[0], zq[2], zq[4], zq[6], zq[7], zq[8], zq[10], zq[12], zq[14]);
            dec_cnt <= filt_cnt;
        end
    end

    // ------------------------------------------------ 128-sample history and its energy
    reg [128*12-1:0] hi, hq;                // sample n in bits [12n +: 12]; 127 is the newest
    wire signed [11:0] old_i = hi[11:0];
    wire signed [11:0] old_q = hq[11:0];
    reg [31:0] energy;
    reg [31:0] win_cnt;
    reg [7:0]  fill;                         // valid samples in the window (saturates at 128)
    wire [23:0] e_new = di * di + dq * dq;
    wire [23:0] e_old = old_i * old_i + old_q * old_q;
    always @(posedge clk) begin
        if (!rst_n || start) begin
            energy <= 32'd0; fill <= 8'd0;
            hi <= {128*12{1'b0}}; hq <= {128*12{1'b0}};
        end else if (dec_valid) begin
            hi <= {di, hi[128*12-1:12]};
            hq <= {dq, hq[128*12-1:12]};
            energy  <= energy + {8'd0, e_new} - {8'd0, e_old};
            win_cnt <= dec_cnt;
            if (!fill[7]) fill <= fill + 8'd1;
        end
    end

    // ------------------------------------------------ correlator: 12 steps = 3 roots x 4 quarters
    reg  [3:0] step;
    reg        run;
    wire [1:0] root    = step[3:2];
    wire [1:0] quarter = step[1:0];
    always @(posedge clk) begin
        if (!rst_n || start) begin run <= 1'b0; step <= 4'd0; end
        else if (dec_valid)            begin run <= fill[7]; step <= 4'd0; end
        else if (run) begin
            if (step == 4'd11) run <= 1'b0;
            step <= step + 4'd1;
        end
    end

    // x * conj(r), r = sr + j si with sr, si = +/-1:
    //   real = xi*sr + xq*si,   imag = xq*sr - xi*si
    wire [127:0] ref_i = (root == 2'd0) ? PSS0_I : (root == 2'd1) ? PSS1_I : PSS2_I;   // 1 = negative
    wire [127:0] ref_q = (root == 2'd0) ? PSS0_Q : (root == 2'd1) ? PSS1_Q : PSS2_Q;
    // the 32 samples and reference signs of this quarter
    wire [32*12-1:0] wi = quarter[1] ? (quarter[0] ? hi[1535:1152] : hi[1151:768])
                                     : (quarter[0] ? hi[767:384]   : hi[383:0]);
    wire [32*12-1:0] wq = quarter[1] ? (quarter[0] ? hq[1535:1152] : hq[1151:768])
                                     : (quarter[0] ? hq[767:384]   : hq[383:0]);
    wire [31:0] sgn_i = quarter[1] ? (quarter[0] ? ref_i[127:96] : ref_i[95:64])
                                : (quarter[0] ? ref_i[63:32]  : ref_i[31:0]);
    wire [31:0] sgn_q = quarter[1] ? (quarter[0] ? ref_q[127:96] : ref_q[95:64])
                                 : (quarter[0] ? ref_q[63:32]  : ref_q[31:0]);

    // adder tree in two clocks: four groups of 8 taps, then the four groups together
    wire signed [16:0] grp_i [0:3];
    wire signed [16:0] grp_q [0:3];
    genvar gg, gt;
    generate
        for (gg = 0; gg < 4; gg = gg + 1) begin : gsum
            wire signed [13:0] li [0:7];
            wire signed [13:0] lq [0:7];
            for (gt = 0; gt < 8; gt = gt + 1) begin : gtap
                localparam N = 8 * gg + gt;
                wire signed [12:0] xi = {wi[12*N + 11], wi[12*N +: 12]};
                wire signed [12:0] xq = {wq[12*N + 11], wq[12*N +: 12]};
                assign li[gt] = (sgn_i[N] ? -xi : xi) + (sgn_q[N] ? -xq :  xq);
                assign lq[gt] = (sgn_i[N] ? -xq : xq) + (sgn_q[N] ?  xi : -xi);
            end
            assign grp_i[gg] = ((li[0] + li[1]) + (li[2] + li[3])) + ((li[4] + li[5]) + (li[6] + li[7]));
            assign grp_q[gg] = ((lq[0] + lq[1]) + (lq[2] + lq[3])) + ((lq[4] + lq[5]) + (lq[6] + lq[7]));
        end
    endgenerate
    reg signed [16:0] gi0, gi1, gi2, gi3, gq0, gq1, gq2, gq3;
    reg signed [18:0] sum_i, sum_q;

    // pipeline: s0 = groups, s1 = tree output, s2 = accumulated halves, then 4 squarings.
    // The next window starts while the last root is still in the pipe, so the sample index and
    // the threshold of a window travel with it.
    reg        v0, v1;  reg [1:0] q0, r0, q1, r1;
    reg signed [19:0] ai, aq, bi, bq;
    reg        v2;  reg [1:0] r2;
    reg [31:0] cnt_a, cnt_b;
    reg [39:0] lim_a, lim_b;
    always @(posedge clk) begin
        v0 <= rst_n && !start && run; q0 <= quarter; r0 <= root;
        gi0 <= grp_i[0]; gi1 <= grp_i[1]; gi2 <= grp_i[2]; gi3 <= grp_i[3];
        gq0 <= grp_q[0]; gq1 <= grp_q[1]; gq2 <= grp_q[2]; gq3 <= grp_q[3];
        v1 <= rst_n && !start && v0; q1 <= q0; r1 <= r0;
        sum_i <= (gi0 + gi1) + (gi2 + gi3);
        sum_q <= (gq0 + gq1) + (gq2 + gq3);
        if (run && step == 4'd0) begin cnt_a <= win_cnt; lim_a <= energy * thresh; end
        if (v2 && r2 == 2'd0)    begin cnt_b <= cnt_a;   lim_b <= lim_a; end
        v2 <= 1'b0;
        if (v1) case (q1)
            2'd0: begin ai <= sum_i;      aq <= sum_q;      end
            2'd1: begin ai <= ai + sum_i; aq <= aq + sum_q; end
            2'd2: begin bi <= sum_i;      bq <= sum_q;      end
            2'd3: begin bi <= bi + sum_i; bq <= bq + sum_q; v2 <= rst_n && !start; r2 <= r1; end
        endcase
    end

    reg signed [19:0] hai, haq, hbi, hbq;
    reg [1:0]  hr;
    reg [2:0]  sq;                          // 4..1 = squaring, 0 = idle
    reg        mdone;
    reg [41:0] macc;
    reg signed [19:0] sqx;
    wire [39:0] sq_out = sqx * sqx;
    always @(*) case (sq)
        3'd4: sqx = hai; 3'd3: sqx = haq; 3'd2: sqx = hbi; default: sqx = hbq;
    endcase
    always @(posedge clk) begin
        mdone <= 1'b0;
        if (!rst_n || start) sq <= 3'd0;
        else begin
            if (sq != 3'd0) begin
                macc  <= ((sq == 3'd4) ? 42'd0 : macc) + {2'b00, sq_out};
                mdone <= (sq == 3'd1);
                sq    <= sq - 3'd1;
            end
            if (v2) sq <= 3'd4;
        end
    end
    // the hold registers for the peak record follow one root behind the squarer
    reg signed [19:0] pai, paq, pbi, pbq;
    reg [1:0]  pr;
    always @(posedge clk) begin
        if (v2) begin hai <= ai; haq <= aq; hbi <= bi; hbq <= bq; hr <= r2; end
        if (sq == 3'd1) begin pai <= hai; paq <= haq; pbi <= hbi; pbq <= hbq; pr <= hr; end
    end

    // ------------------------------------------------ threshold and peak tracking
    reg  [6:0]  hold;
    reg         tracking;
    always @(posedge clk) begin
        if (!rst_n) begin
            searching <= 1'b0; found <= 1'b0; tracking <= 1'b0; metric <= 42'd0; hold <= 7'd0;
            nid2 <= 2'd0; pos <= 32'd0; a_i <= 20'sd0; a_q <= 20'sd0; b_i <= 20'sd0; b_q <= 20'sd0;
        end else if (start) begin
            searching <= 1'b1; found <= 1'b0; tracking <= 1'b0; metric <= 42'd0; hold <= 7'd0;
        end else if (searching) begin
            if (mdone && macc > {2'b00, lim_b} && macc > metric) begin
                metric <= macc; nid2 <= pr; pos <= cnt_b;
                a_i <= pai; a_q <= paq; b_i <= pbi; b_q <= pbq;
                tracking <= 1'b1; hold <= 7'd64;
            end else if (tracking && dec_valid) begin
                hold <= hold - 7'd1;
                if (hold == 7'd1) begin searching <= 1'b0; found <= 1'b1; tracking <= 1'b0; end
            end
        end
    end
endmodule

`default_nettype wire
