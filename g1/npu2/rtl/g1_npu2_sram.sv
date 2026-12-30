// Aurora NPU2: on-chip memories. In simulation and on an FPGA they are plain
// arrays; with IHP_SRAM defined they are IHP SG13G2 single-port macros.
`default_nettype none

// one single-port memory, read data one clock after the address, held until the next read
module g1_npu2_ram #(
    parameter int AW = 11
) (
    input  wire          clk,
    input  wire          en,
    input  wire          we,
    input  wire [AW-1:0] addr,
    input  wire [63:0]   din,
    output wire [63:0]   dout
);
`ifdef IHP_SRAM
    // test after manufacture, see g1/rev1/rtl/g1r1_selftest.sv
    wire ten, tmen, twen, tren; wire [AW-1:0] taddr; wire [63:0] tdin;
    g1r1_memtest_at #(.AW(AW), .DW(64)) u_mt (.clk, .en(ten), .men(tmen), .wen(twen), .ren(tren), .addr(taddr), .din(tdin), .dout);
    if (AW == 11) begin : g_2k
        RM_IHPSG13_1P_2048x64_c2_bm_bist u (.A_CLK(clk), .A_MEN(en), .A_WEN(we), .A_REN(!we), .A_ADDR(addr), .A_DIN(din),
            .A_DLY(1'b1), .A_DOUT(dout), .A_BM(64'hFFFF_FFFF_FFFF_FFFF), .A_BIST_CLK(clk), .A_BIST_EN(ten), .A_BIST_MEN(tmen),
            .A_BIST_WEN(twen), .A_BIST_REN(tren), .A_BIST_ADDR(taddr), .A_BIST_DIN(tdin), .A_BIST_BM(64'hFFFF_FFFF_FFFF_FFFF));
    end else begin : g_64
        RM_IHPSG13_1P_64x64_c2_bm_bist u (.A_CLK(clk), .A_MEN(en), .A_WEN(we), .A_REN(!we), .A_ADDR(addr), .A_DIN(din),
            .A_DLY(1'b1), .A_DOUT(dout), .A_BM(64'hFFFF_FFFF_FFFF_FFFF), .A_BIST_CLK(clk), .A_BIST_EN(ten), .A_BIST_MEN(tmen),
            .A_BIST_WEN(twen), .A_BIST_REN(tren), .A_BIST_ADDR(taddr), .A_BIST_DIN(tdin), .A_BIST_BM(64'hFFFF_FFFF_FFFF_FFFF));
    end
`else
    logic [63:0] mem [0:(1<<AW)-1];
    logic [63:0] q;
    always_ff @(posedge clk) if (en) begin if (we) mem[addr] <= din; else q <= mem[addr]; end
    assign dout = q;
`endif
endmodule

// 64 KB picture memory: four banks, one read and one write per clock when they
// hit different banks. The write always goes ahead; `rgnt` is low when the read lost.
module g1_npu2_fmem (
    input  wire         clk,
    input  wire         ren,
    input  wire  [12:0] raddr,
    output wire         rgnt,
    output wire  [63:0] rdata,
    input  wire         wen,
    input  wire  [12:0] waddr,
    input  wire  [63:0] wdata
);
    assign rgnt = !(wen && waddr[1:0] == raddr[1:0]);
    logic [1:0]  rb;
    wire  [63:0] q [0:3];
    always_ff @(posedge clk) if (ren && rgnt) rb <= raddr[1:0];
    for (genvar b = 0; b < 4; b++) begin : g_bank
        wire w = wen && waddr[1:0] == 2'(b);
        wire r = ren && raddr[1:0] == 2'(b);
        g1_npu2_ram #(.AW(11)) u (.clk, .en(w || r), .we(w), .addr(w ? waddr[12:2] : raddr[12:2]), .din(wdata), .dout(q[b]));
    end
    assign rdata = q[rb];
endmodule

`default_nettype wire
