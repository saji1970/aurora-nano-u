// Port lists of the IHP cells and SRAM blocks used by hand; the library supplies the contents.
(* blackbox *)
module sg13g2_dlygate4sd3_1 (input A, output X);
endmodule
(* blackbox *)
module RM_IHPSG13_1P_512x64_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [8:0] A_ADDR, input [63:0] A_DIN, input A_DLY,
    output [63:0] A_DOUT, input [63:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [8:0] A_BIST_ADDR, input [63:0] A_BIST_DIN, input [63:0] A_BIST_BM);
endmodule
(* blackbox *)
module RM_IHPSG13_1P_256x48_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [7:0] A_ADDR, input [47:0] A_DIN, input A_DLY,
    output [47:0] A_DOUT, input [47:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [7:0] A_BIST_ADDR, input [47:0] A_BIST_DIN, input [47:0] A_BIST_BM);
endmodule
