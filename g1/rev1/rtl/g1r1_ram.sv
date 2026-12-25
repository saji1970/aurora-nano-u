// Memory with one write port and one read port (data one clock after the address).
// Reading an address in the clock it is written gives undefined data.
// For the 130 nm layout (AURORA_IHP130_SRAM) it is one of IHP's two-port SRAM blocks.
`default_nettype none

module g1r1_ram #(
    parameter int AW = 9,
    parameter int DW = 32
) (
    input  wire           clk,
    input  wire           we,
    input  wire  [AW-1:0] waddr,
    input  wire  [DW-1:0] wdata,
    input  wire  [AW-1:0] raddr,
    output logic [DW-1:0] rdata
);
`ifdef AURORA_IHP130_SRAM
    `define G1R1_IHP_2P(CELL, A, D) \
        wire [D-1:0] q; \
        assign rdata = q[DW-1:0]; \
        CELL u_ram ( \
            .A_CLK(clk), .A_MEN(we), .A_WEN(we), .A_REN(1'b0), .A_ADDR(A'(waddr)), .A_DIN(D'(wdata)), .A_BM('1), .A_DLY(1'b1), .A_DOUT(), \
            .B_CLK(clk), .B_MEN(1'b1), .B_WEN(1'b0), .B_REN(1'b1), .B_ADDR(A'(raddr)), .B_DIN('0), .B_BM('0), .B_DLY(1'b1), .B_DOUT(q), \
            .A_BIST_CLK(1'b0), .A_BIST_EN(1'b0), .A_BIST_MEN(1'b0), .A_BIST_WEN(1'b0), .A_BIST_REN(1'b0), .A_BIST_ADDR('0), .A_BIST_DIN('0), .A_BIST_BM('0), \
            .B_BIST_CLK(1'b0), .B_BIST_EN(1'b0), .B_BIST_MEN(1'b0), .B_BIST_WEN(1'b0), .B_BIST_REN(1'b0), .B_BIST_ADDR('0), .B_BIST_DIN('0), .B_BIST_BM('0));
    if (AW == 9 && DW == 32) begin : g_512x32
        `G1R1_IHP_2P(RM_IHPSG13_2P_512x32_c2_bm_bist, 9, 32)
    end else if (AW == 9 && DW == 8) begin : g_512x8
        `G1R1_IHP_2P(RM_IHPSG13_2P_512x8_c2_bm_bist, 9, 8)
    end else if (AW == 8 && DW == 8) begin : g_256x8
        `G1R1_IHP_2P(RM_IHPSG13_2P_256x8_c2_bm_bist, 8, 8)
    end else if (AW <= 8 && DW <= 16) begin : g_256x16
        `G1R1_IHP_2P(RM_IHPSG13_2P_256x16_c2_bm_bist, 8, 16)
    end else begin : g_none
        $error("no SRAM block for this size");
    end
`else
    logic [DW-1:0] mem [0:(1<<AW)-1];
    always_ff @(posedge clk) begin
        if (we) mem[waddr] <= wdata;
        rdata <= mem[raddr];
    end
`endif
endmodule

`default_nettype wire
