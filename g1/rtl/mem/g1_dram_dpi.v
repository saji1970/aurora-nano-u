// Simulation DRAM: the memory controller's far side is a C++ model reached
// through DPI-C (sim/g1_tb.cpp). Stands in for LPDDR5X behind the G1 memory
// controller; on FPGA the same port goes to the board's DDR3/DDR4 controller.
`default_nettype none

module g1_dram_dpi #(
    parameter LATENCY = 2      // clocks from request to answer
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        req,
    input  wire [31:0] addr,
    input  wire        we,
    input  wire [3:0]  be,
    input  wire [31:0] wdata,
    output reg         ack,
    output reg  [31:0] rdata
);
    import "DPI-C" function int  g1_dram_read(input int a);
    import "DPI-C" function void g1_dram_write(input int a, input int d, input int be);

    reg [3:0] cnt;
    always @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= 32'd0; cnt <= 4'd0;
        end else begin
            ack <= 1'b0;
            if (req && !ack) begin
                if (cnt == LATENCY - 1) begin
                    cnt <= 4'd0;
                    ack <= 1'b1;
                    if (we) g1_dram_write(addr, wdata, {28'd0, be});
                    else    rdata <= g1_dram_read(addr);
                end else
                    cnt <= cnt + 4'd1;
            end
        end
    end
endmodule

`default_nettype wire
