// Function of the two IHP SRAM macros the NPU2 uses, for gate-level simulation.
module g1_ihp_1p #(parameter AW = 6) (input CLK, MEN, WEN, REN, input [AW-1:0] A, input [63:0] D, output reg [63:0] Q);
    reg [63:0] m [0:(1<<AW)-1];
    always @(posedge CLK) if (MEN) begin if (WEN) m[A] <= D; if (REN) Q <= WEN ? D : m[A]; end
endmodule
`define MACRO(NAME, W) \
module NAME (input A_CLK, A_MEN, A_WEN, A_REN, input [W-1:0] A_ADDR, input [63:0] A_DIN, input A_DLY, output [63:0] A_DOUT, input [63:0] A_BM, \
    input A_BIST_CLK, A_BIST_EN, A_BIST_MEN, A_BIST_WEN, A_BIST_REN, input [W-1:0] A_BIST_ADDR, input [63:0] A_BIST_DIN, A_BIST_BM); \
    g1_ihp_1p #(W) u (A_CLK, A_MEN, A_WEN, A_REN, A_ADDR, A_DIN, A_DOUT); \
endmodule
`MACRO(RM_IHPSG13_1P_2048x64_c2_bm_bist, 11)
`MACRO(RM_IHPSG13_1P_64x64_c2_bm_bist, 6)
