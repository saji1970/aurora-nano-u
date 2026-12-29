// The caches' memories, built from IHP's ready-made SG13G2 SRAM blocks. These two
// modules replace the behavioural ones of the same name in the HPDcache.
//   tags:  256 x 48,  one   RM_IHPSG13_1P_256x48  per way (4 + 8)
//   data:  512 x 128, two   RM_IHPSG13_1P_512x64  per array (2 + 4)
module hpdcache_sram_1rw #(
    parameter int unsigned ADDR_SIZE = 0,
    parameter int unsigned DATA_SIZE = 0,
    parameter int unsigned DEPTH = 2**ADDR_SIZE,
    parameter int unsigned NDATA = 1
) (
    input  logic                            clk,
    input  logic                            rst_n,
    input  logic                            cs,
    input  logic                            we,
    input  logic [ADDR_SIZE-1:0]            addr,
    input  logic [NDATA-1:0][DATA_SIZE-1:0] wdata,
    output logic [NDATA-1:0][DATA_SIZE-1:0] rdata
);
    if (ADDR_SIZE != 8 || NDATA * DATA_SIZE != 48) $error("no SRAM block for this size");
    wire ten, tmen, twen, tren; wire [7:0] taddr; wire [47:0] tdin;
    g1r1_memtest_at #(.AW(8), .DW(48)) u_mt (.clk, .en(ten), .men(tmen), .wen(twen), .ren(tren), .addr(taddr), .din(tdin), .dout(rdata));
    RM_IHPSG13_1P_256x48_c2_bm_bist u_ram (
        .A_CLK(clk), .A_MEN(cs), .A_WEN(we), .A_REN(!we), .A_ADDR(addr), .A_DIN(wdata), .A_BM('1), .A_DLY(1'b1), .A_DOUT(rdata),
        .A_BIST_CLK(clk), .A_BIST_EN(ten), .A_BIST_MEN(tmen), .A_BIST_WEN(twen), .A_BIST_REN(tren),
        .A_BIST_ADDR(taddr), .A_BIST_DIN(tdin), .A_BIST_BM('1));
endmodule

module hpdcache_sram_wbyteenable_1rw #(
    parameter int unsigned ADDR_SIZE = 0,
    parameter int unsigned DATA_SIZE = 0,
    parameter int unsigned DEPTH = 2**ADDR_SIZE,
    parameter int unsigned NDATA = 1
) (
    input  logic                              clk,
    input  logic                              rst_n,
    input  logic                              cs,
    input  logic                              we,
    input  logic [ADDR_SIZE-1:0]              addr,
    input  logic [NDATA-1:0][DATA_SIZE-1:0]   wdata,
    input  logic [NDATA-1:0][DATA_SIZE/8-1:0] wbyteenable,
    output logic [NDATA-1:0][DATA_SIZE-1:0]   rdata
);
    if (ADDR_SIZE != 9 || NDATA * DATA_SIZE != 128) $error("no SRAM block for this size");
    wire [127:0] d = wdata;
    wire [15:0]  be = wbyteenable;
    wire [127:0] q;
    assign rdata = q;
    for (genvar h = 0; h < 2; h++) begin : g_half
        wire [63:0] bm;
        for (genvar i = 0; i < 8; i++) assign bm[8*i +: 8] = {8{be[8*h + i]}};
        wire ten, tmen, twen, tren; wire [8:0] taddr; wire [63:0] tdin;
        g1r1_memtest_at #(.AW(9), .DW(64)) u_mt (.clk, .en(ten), .men(tmen), .wen(twen), .ren(tren), .addr(taddr), .din(tdin), .dout(q[64*h +: 64]));
        RM_IHPSG13_1P_512x64_c2_bm_bist u_ram (
            .A_CLK(clk), .A_MEN(cs && (!we || |be[8*h +: 8])), .A_WEN(we), .A_REN(!we), .A_ADDR(addr), .A_DIN(d[64*h +: 64]), .A_BM(bm),
            .A_DLY(1'b1), .A_DOUT(q[64*h +: 64]),
            .A_BIST_CLK(clk), .A_BIST_EN(ten), .A_BIST_MEN(tmen), .A_BIST_WEN(twen), .A_BIST_REN(tren),
            .A_BIST_ADDR(taddr), .A_BIST_DIN(tdin), .A_BIST_BM('1));
    end
endmodule
