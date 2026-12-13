// Aurora G1 boot ROM (4 KB). Contents come from sw/bootrom (hex, one 32-bit
// word per line). On silicon this is a mask ROM; on FPGA a block RAM.
`default_nettype none

module g1_bootrom #(
    parameter WORDS     = 1024,
    parameter INIT_FILE = "bootrom.hex"
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        req,
    input  wire [31:0] addr,
    output reg         ack,
    output reg  [31:0] rdata
);
    reg [31:0] rom [0:WORDS-1];
    initial $readmemh(INIT_FILE, rom);

    always @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= 32'd0;
        end else begin
            ack   <= req && !ack;
            rdata <= rom[addr[$clog2(WORDS)+1:2]];
        end
    end
endmodule

`default_nettype wire
