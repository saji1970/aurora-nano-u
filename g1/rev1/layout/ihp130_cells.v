// Port lists of the IHP cells and SRAM blocks used by hand; the library supplies the contents.
// one bit of the owner's key, our own cell (layout/keybit.py)
(* blackbox *)
module aurora_keybit (output Q);
endmodule
(* blackbox *)
module sg13g2_dlygate4sd3_1 (input A, output X);
endmodule
(* blackbox *)
module sg13g2_buf_1 (input A, output X);
endmodule
(* blackbox *)
module sg13g2_mux2_1 (input A0, input A1, input S, output X);
endmodule
(* blackbox *)
module RM_IHPSG13_1P_512x64_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [8:0] A_ADDR, input [63:0] A_DIN, input A_DLY,
    output [63:0] A_DOUT, input [63:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [8:0] A_BIST_ADDR, input [63:0] A_BIST_DIN, input [63:0] A_BIST_BM);
endmodule
(* blackbox *)
module RM_IHPSG13_1P_2048x64_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [10:0] A_ADDR, input [63:0] A_DIN, input A_DLY,
    output [63:0] A_DOUT, input [63:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [10:0] A_BIST_ADDR, input [63:0] A_BIST_DIN, input [63:0] A_BIST_BM);
endmodule
(* blackbox *)
module RM_IHPSG13_1P_64x64_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [5:0] A_ADDR, input [63:0] A_DIN, input A_DLY,
    output [63:0] A_DOUT, input [63:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [5:0] A_BIST_ADDR, input [63:0] A_BIST_DIN, input [63:0] A_BIST_BM);
endmodule
(* blackbox *)
module RM_IHPSG13_1P_256x64_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [7:0] A_ADDR, input [63:0] A_DIN, input A_DLY,
    output [63:0] A_DOUT, input [63:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [7:0] A_BIST_ADDR, input [63:0] A_BIST_DIN, input [63:0] A_BIST_BM);
endmodule
(* blackbox *)
module RM_IHPSG13_1P_256x48_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [7:0] A_ADDR, input [47:0] A_DIN, input A_DLY,
    output [47:0] A_DOUT, input [47:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [7:0] A_BIST_ADDR, input [47:0] A_BIST_DIN, input [47:0] A_BIST_BM);
endmodule
(* blackbox *)
module RM_IHPSG13_2P_512x32_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [8:0] A_ADDR, input [31:0] A_DIN, input A_DLY,
    output [31:0] A_DOUT, input [31:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [8:0] A_BIST_ADDR, input [31:0] A_BIST_DIN, input [31:0] A_BIST_BM,
    input B_CLK, input B_MEN, input B_WEN, input B_REN, input [8:0] B_ADDR, input [31:0] B_DIN, input B_DLY,
    output [31:0] B_DOUT, input [31:0] B_BM,
    input B_BIST_CLK, input B_BIST_EN, input B_BIST_MEN, input B_BIST_WEN, input B_BIST_REN,
    input [8:0] B_BIST_ADDR, input [31:0] B_BIST_DIN, input [31:0] B_BIST_BM);
endmodule
(* blackbox *)
module RM_IHPSG13_2P_512x8_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [8:0] A_ADDR, input [7:0] A_DIN, input A_DLY,
    output [7:0] A_DOUT, input [7:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [8:0] A_BIST_ADDR, input [7:0] A_BIST_DIN, input [7:0] A_BIST_BM,
    input B_CLK, input B_MEN, input B_WEN, input B_REN, input [8:0] B_ADDR, input [7:0] B_DIN, input B_DLY,
    output [7:0] B_DOUT, input [7:0] B_BM,
    input B_BIST_CLK, input B_BIST_EN, input B_BIST_MEN, input B_BIST_WEN, input B_BIST_REN,
    input [8:0] B_BIST_ADDR, input [7:0] B_BIST_DIN, input [7:0] B_BIST_BM);
endmodule
(* blackbox *)
module RM_IHPSG13_2P_256x8_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [7:0] A_ADDR, input [7:0] A_DIN, input A_DLY,
    output [7:0] A_DOUT, input [7:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [7:0] A_BIST_ADDR, input [7:0] A_BIST_DIN, input [7:0] A_BIST_BM,
    input B_CLK, input B_MEN, input B_WEN, input B_REN, input [7:0] B_ADDR, input [7:0] B_DIN, input B_DLY,
    output [7:0] B_DOUT, input [7:0] B_BM,
    input B_BIST_CLK, input B_BIST_EN, input B_BIST_MEN, input B_BIST_WEN, input B_BIST_REN,
    input [7:0] B_BIST_ADDR, input [7:0] B_BIST_DIN, input [7:0] B_BIST_BM);
endmodule
(* blackbox *)
module RM_IHPSG13_2P_256x16_c2_bm_bist (
    input A_CLK, input A_MEN, input A_WEN, input A_REN, input [7:0] A_ADDR, input [15:0] A_DIN, input A_DLY,
    output [15:0] A_DOUT, input [15:0] A_BM,
    input A_BIST_CLK, input A_BIST_EN, input A_BIST_MEN, input A_BIST_WEN, input A_BIST_REN,
    input [7:0] A_BIST_ADDR, input [15:0] A_BIST_DIN, input [15:0] A_BIST_BM,
    input B_CLK, input B_MEN, input B_WEN, input B_REN, input [7:0] B_ADDR, input [15:0] B_DIN, input B_DLY,
    output [15:0] B_DOUT, input [15:0] B_BM,
    input B_BIST_CLK, input B_BIST_EN, input B_BIST_MEN, input B_BIST_WEN, input B_BIST_REN,
    input [7:0] B_BIST_ADDR, input [15:0] B_BIST_DIN, input [15:0] B_BIST_BM);
endmodule
// Pads. Their supply pins are connected by name in the layout (layout/padring.tcl)
(* blackbox *)
module sg13g2_IOPadIn (input wire pad, output wire p2c);
endmodule
(* blackbox *)
module sg13g2_IOPadOut4mA (output wire pad, input wire c2p);
endmodule
(* blackbox *)
module sg13g2_IOPadTriOut4mA (output wire pad, input wire c2p, input wire c2p_en);
endmodule
(* blackbox *)
module sg13g2_IOPadInOut4mA (inout wire pad, input wire c2p, input wire c2p_en, output wire p2c);
endmodule
(* blackbox *)
module sg13g2_IOPadOut16mA (output wire pad, input wire c2p);
endmodule
(* blackbox *)
module sg13g2_IOPadTriOut16mA (output wire pad, input wire c2p, input wire c2p_en);
endmodule
(* blackbox *)
module sg13g2_IOPadInOut16mA (inout wire pad, input wire c2p, input wire c2p_en, output wire p2c);
endmodule
(* blackbox *)
module sg13g2_IOPadOut30mA (output wire pad, input wire c2p);
endmodule
(* blackbox *)
module sg13g2_IOPadTriOut30mA (output wire pad, input wire c2p, input wire c2p_en);
endmodule
(* blackbox *)
module sg13g2_IOPadInOut30mA (inout wire pad, input wire c2p, input wire c2p_en, output wire p2c);
endmodule
(* blackbox *)
module sg13g2_IOPadIOVdd ();
endmodule
(* blackbox *)
module sg13g2_IOPadIOVss ();
endmodule
(* blackbox *)
module sg13g2_IOPadVdd ();
endmodule
(* blackbox *)
module sg13g2_IOPadVss ();
endmodule
