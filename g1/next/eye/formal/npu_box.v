// The AI engine as a closed box: whatever it does, every output may depend on every input.
(* blackbox *) module g1_npu2 #(parameter RQ = 2) (input clk, input rst_n, input req, input [31:0] addr, input we, input [31:0] wdata, output ack, output [31:0] rdata, output irq,
  output m_req, output [31:0] m_addr, output m_we, output [7:0] m_be, output [63:0] m_wdata, input m_gnt, input m_rvalid, input [63:0] m_rdata);
endmodule
