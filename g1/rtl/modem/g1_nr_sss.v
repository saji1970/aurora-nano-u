// 5G NR SSS search (3GPP TS 38.211, 7.4.2.3).
//
// Firmware writes 127 signed soft values (the received SSS, with the channel taken out using
// the PSS). This engine correlates them with all 336 sequences for the known NID2
// and returns the best NID1, its score and the runner-up score. 336 x 128 = 43,008 clocks.
`default_nettype none

module g1_nr_sss (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               wr_en,
    input  wire        [6:0]  wr_addr,
    input  wire signed [15:0] wr_data,
    input  wire               start,
    input  wire        [1:0]  nid2,
    output reg                busy,
    output reg                done,          // one-clock pulse
    output reg         [8:0]  nid1,
    output reg  signed [23:0] best,
    output reg  signed [23:0] second
);
    `include "g1_nr_sss_ref.vh"              // SSS_X0, SSS_X1: 127-bit m-sequences

    reg signed [15:0] softv [0:127];
    reg signed [15:0] rd;
    reg [6:0] n;
    always @(posedge clk) begin
        if (wr_en) softv[wr_addr] <= wr_data;
        rd <= softv[n];
    end

    function [6:0] inc127;                   // (a + 1) mod 127
        input [6:0] a;
        inc127 = (a == 7'd126) ? 7'd0 : a + 7'd1;
    endfunction

    reg [8:0]  cand;                         // NID1 under test
    reg [6:0]  m0, m1;                       // cyclic shifts for this candidate
    reg [6:0]  p0, p1;                       // running positions
    reg        neg, vld;
    reg signed [23:0] acc;
    wire signed [23:0] term = neg ? -{{8{rd[15]}}, rd} : {{8{rd[15]}}, rd};
    wire signed [23:0] sum  = acc + term;
    wire       last_n = (n == 7'd127);

    always @(posedge clk) begin
        done <= 1'b0;
        if (!rst_n) begin
            busy <= 1'b0; n <= 7'd0; vld <= 1'b0; cand <= 9'd0; nid1 <= 9'd0;
            best <= 24'sd0; second <= 24'sd0; acc <= 24'sd0;
        end else if (start) begin
            busy <= 1'b1; n <= 7'd0; vld <= 1'b0; cand <= 9'd0; acc <= 24'sd0; nid1 <= 9'd0;
            best <= -24'sd8388608; second <= -24'sd8388608;
            m0 <= {3'd0, nid2, 2'b00} + {5'd0, nid2};       // 15 floor(NID1/112) + 5 NID2
            m1 <= 7'd0;                                     // NID1 mod 112
            p0 <= {3'd0, nid2, 2'b00} + {5'd0, nid2};
            p1 <= 7'd0;
        end else if (busy) begin
            // address n this clock, data and sign next clock; n = 127 is the closing slot
            neg <= SSS_X0[p0] ^ SSS_X1[p1];
            vld <= !last_n;
            if (vld) acc <= sum;
            if (!last_n) begin
                n <= n + 7'd1; p0 <= inc127(p0); p1 <= inc127(p1);
            end else begin
                if (sum > best) begin best <= sum; second <= best; nid1 <= cand; end
                else if (sum > second) second <= sum;
                acc <= 24'sd0; n <= 7'd0; vld <= 1'b0;
                cand <= cand + 9'd1;
                if (m1 == 7'd111) begin m1 <= 7'd0; p1 <= 7'd0; m0 <= m0 + 7'd15; p0 <= m0 + 7'd15; end
                else              begin m1 <= m1 + 7'd1; p1 <= m1 + 7'd1; p0 <= m0; end
                if (cand == 9'd335) begin busy <= 1'b0; done <= 1'b1; end
            end
        end
    end
endmodule

`default_nettype wire
