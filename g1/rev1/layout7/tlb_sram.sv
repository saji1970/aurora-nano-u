// The memories of the CPU's shared TLB (64 page table entries in two ways, each with its tag: four times
// 64 x 64). CVA6's own tc_sram_wrapper has its memory between "synthesis translate_off" and "translate_on":
// every simulation sees it, but the layout flow leaves the module empty, and the CPU can never finish an
// address translation. This module replaces it. The block has the name of IHP's, so it fits both processes.
module tc_sram_wrapper #(
    parameter int unsigned NumWords = 1024, DataWidth = 128, ByteWidth = 8, NumPorts = 2, Latency = 1,
    parameter SimInit = "none", parameter bit PrintSimCfg = 0,
    parameter int unsigned AddrWidth = (NumWords > 1) ? $clog2(NumWords) : 1, BeWidth = (DataWidth + ByteWidth - 1) / ByteWidth
) (
    input  logic                               clk_i, rst_ni,
    input  logic [NumPorts-1:0]                req_i, we_i,
    input  logic [NumPorts-1:0][AddrWidth-1:0] addr_i,
    input  logic [NumPorts-1:0][DataWidth-1:0] wdata_i,
    input  logic [NumPorts-1:0][BeWidth-1:0]   be_i,                // the TLB always writes whole words
    output logic [NumPorts-1:0][DataWidth-1:0] rdata_o
);
    if (NumWords != 64 || DataWidth != 64 || NumPorts != 1 || Latency != 1) $error("no SRAM block for this size");
    wire ten, tmen, twen, tren; wire [5:0] taddr; wire [63:0] tdin;
    g1r1_memtest_at #(.AW(6), .DW(64)) u_mt (.clk(clk_i), .en(ten), .men(tmen), .wen(twen), .ren(tren), .addr(taddr), .din(tdin), .dout(rdata_o[0]));
    RM_IHPSG13_1P_64x64_c2_bm_bist u_ram (
        .A_CLK(clk_i), .A_MEN(req_i[0]), .A_WEN(we_i[0]), .A_REN(!we_i[0]), .A_ADDR(addr_i[0]), .A_DIN(wdata_i[0]), .A_BM('1), .A_DLY(1'b1), .A_DOUT(rdata_o[0]),
        .A_BIST_CLK(clk_i), .A_BIST_EN(ten), .A_BIST_MEN(tmen), .A_BIST_WEN(twen), .A_BIST_REN(tren),
        .A_BIST_ADDR(taddr), .A_BIST_DIN(tdin), .A_BIST_BM('1));
endmodule
