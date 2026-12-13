// Single-port on-chip RAM with byte enables and a one-cycle bus answer.
// Used as the DRAM stand-in on small FPGAs and for firmware-only builds.
`default_nettype none

module g1_sram #(
    parameter WORDS     = 16384,
    parameter INIT_FILE = ""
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
    localparam AW = $clog2(WORDS);
    reg [31:0] mem [0:WORDS-1];
    initial if (INIT_FILE != "") $readmemh(INIT_FILE, mem);

    wire [AW-1:0] wa = addr[AW+1:2];
    integer i;
    always @(posedge clk) begin
        if (req && !ack && we)
            for (i = 0; i < 4; i = i + 1)
                if (be[i]) mem[wa][8*i +: 8] <= wdata[8*i +: 8];
        rdata <= mem[wa];
    end
    always @(posedge clk) begin
        if (!rst_n) ack <= 1'b0;
        else        ack <= req && !ack;
    end
endmodule

`default_nettype wire
