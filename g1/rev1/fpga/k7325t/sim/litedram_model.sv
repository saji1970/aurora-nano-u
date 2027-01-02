// Simulation: LiteDRAM's real controller on its DDR3 model (litedram_gen --sim), set up the way
// its firmware does it. On the board the small processor inside LiteDRAM does this and also measures the delays.
`default_nettype none
module litedram_model (
    input  wire          clk, input wire rst_n,
    output logic         ready,
    input  wire          cmd_valid, output wire cmd_ready, input wire cmd_we, input wire [24:0] cmd_addr,
    input  wire          wdata_valid, output wire wdata_ready, input wire [31:0] wdata_we, input wire [255:0] wdata_data,
    output wire          rdata_valid, input wire rdata_ready, output wire [255:0] rdata_data
);
    // register (word address), value, clocks to wait. The values are those of generated/sdram_phy.h.
    localparam int N = 27;
    localparam logic [0:N-1][43:0] S = {
        12'h403, 16'h000, 16'd1, 12'h404, 16'h0, 16'd1, 12'h400, 16'hC, 16'd600,          // release reset
        12'h400, 16'hE, 16'd200,                                                          // clock enable
        12'h403, 16'h200, 16'd1, 12'h404, 16'h2, 16'd1, 12'h401, 16'hF, 16'd1, 12'h402, 16'h1, 16'd20,   // mode register 2
        12'h403, 16'h000, 16'd1, 12'h404, 16'h3, 16'd1, 12'h401, 16'hF, 16'd1, 12'h402, 16'h1, 16'd20,   // 3
        12'h403, 16'h006, 16'd1, 12'h404, 16'h1, 16'd1, 12'h401, 16'hF, 16'd1, 12'h402, 16'h1, 16'd20,   // 1
        12'h403, 16'h520, 16'd1, 12'h404, 16'h0, 16'd1, 12'h401, 16'hF, 16'd1, 12'h402, 16'h1, 16'd600,  // 0
        12'h403, 16'h400, 16'd1, 12'h401, 16'h3, 16'd1, 12'h402, 16'h1, 16'd600,          // ZQ
        12'h400, 16'h1, 16'd10,                                                           // over to the controller
        12'h000, 16'h1, 16'd10 };
    logic [5:0]  n; logic [15:0] w; logic stb; wire ack;
    wire [11:0] sa; wire [15:0] sd, sw;
    assign {sa, sd, sw} = S[n];
    always_ff @(posedge clk)
        if (!rst_n) begin n <= '0; w <= 16'd100; stb <= 1'b0; ready <= 1'b0; end
        else if (stb) begin if (ack) begin stb <= 1'b0; w <= sw; n <= n + 6'd1; end end
        else if (w != '0) w <= w - 16'd1;
        else if (n == 6'(N)) ready <= 1'b1;
        else stb <= 1'b1;
    litedram_sim u (
        .clk, .init_done(), .init_error(), .sim_trace(1'b0), .user_clk(), .user_rst(),
        .user_port_soc_cmd_addr(cmd_addr), .user_port_soc_cmd_ready(cmd_ready), .user_port_soc_cmd_valid(cmd_valid), .user_port_soc_cmd_we(cmd_we),
        .user_port_soc_rdata_data(rdata_data), .user_port_soc_rdata_ready(rdata_ready), .user_port_soc_rdata_valid(rdata_valid),
        .user_port_soc_wdata_data(wdata_data), .user_port_soc_wdata_ready(wdata_ready), .user_port_soc_wdata_valid(wdata_valid), .user_port_soc_wdata_we(wdata_we),
        .wb_ctrl_ack(ack), .wb_ctrl_adr({18'd0, sa}), .wb_ctrl_bte(2'd0), .wb_ctrl_cti(3'd0), .wb_ctrl_cyc(stb), .wb_ctrl_dat_r(), .wb_ctrl_dat_w({16'd0, sd}),
        .wb_ctrl_err(), .wb_ctrl_sel(4'hF), .wb_ctrl_stb(stb), .wb_ctrl_we(1'b1));
endmodule

// bridge and memory alone, for bridge_tb.cpp
module bridge_top (
    input  wire clk, input wire uclk, input wire rst_n, input wire restart, output logic ready,
    input  wire req, input wire [31:0] addr, input wire we, input wire [7:0] be, input wire [63:0] wdata,
    output wire gnt, output wire rvalid, output wire [63:0] rdata
);
    wire cv, cr, cw, wv, wr, rv, rr, rdy; wire [24:0] ca; wire [31:0] wm; wire [255:0] wd, rd;
    logic [1:0] rs; logic [1:0] us;
    always_ff @(posedge clk)  begin rs <= {rs[0], rdy}; ready <= rs[1]; end
    always_ff @(posedge uclk) us <= {us[0], rst_n};
    litedram_model u_ram (.clk(uclk), .rst_n(us[1]), .ready(rdy), .cmd_valid(cv), .cmd_ready(cr), .cmd_we(cw), .cmd_addr(ca),
        .wdata_valid(wv), .wdata_ready(wr), .wdata_we(wm), .wdata_data(wd), .rdata_valid(rv), .rdata_ready(rr), .rdata_data(rd));
    g1r1_litedram u_br (.clk, .rst_n(ready), .restart, .req(req && ready), .addr, .we, .be, .wdata, .gnt, .rvalid, .rdata,
        .uclk, .urst_n(rdy), .cmd_valid(cv), .cmd_ready(cr), .cmd_we(cw), .cmd_addr(ca),
        .wdata_valid(wv), .wdata_ready(wr), .wdata_we(wm), .wdata_data(wd), .rdata_valid(rv), .rdata_ready(rr), .rdata_data(rd));
endmodule
`default_nettype wire
