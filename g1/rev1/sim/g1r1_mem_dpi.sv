// Simulation DRAM behind the 64-bit memory port: C++ storage (sim/g1r1_tb.cpp)
// with a fixed read latency, one request per clock.
`default_nettype none
module g1r1_mem_dpi #(
    parameter int LATENCY = 6
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [7:0]  be,
    input  wire  [63:0] wdata,
    output wire         gnt,
    output wire         rvalid,
    output wire  [63:0] rdata
);
    import "DPI-C" function longint g1r1_mem_read(input int a);
    import "DPI-C" function void    g1r1_mem_write(input int a, input longint d, input int be);
    logic [LATENCY-1:0]       v;
    logic [LATENCY-1:0][63:0] d;
    assign gnt    = 1'b1;
    assign rvalid = v[LATENCY-1];
    assign rdata  = d[LATENCY-1];
    always_ff @(posedge clk) begin
        if (!rst_n) v <= '0;
        else begin
            v <= {v[LATENCY-2:0], req && !we};
            d <= {d[LATENCY-2:0], (req && !we) ? g1r1_mem_read(addr) : 64'd0};
            if (req && we) g1r1_mem_write(addr, wdata, {24'd0, be});
        end
    end
endmodule
`default_nettype wire
