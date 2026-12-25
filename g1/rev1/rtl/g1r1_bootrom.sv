// Aurora G1 rev 1: boot ROM, 8 KB, on the 32-bit device bus.
`default_nettype none

module g1r1_bootrom #(
    parameter INIT_FILE = "bootrom.hex"
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req,
    input  wire  [31:0] addr,
    output logic        ack,
    output logic [31:0] rdata
);
    logic [31:0] rom [0:2047];
    initial $readmemh(INIT_FILE, rom);
    always_ff @(posedge clk) begin
        ack   <= rst_n && req && !ack;
        rdata <= rom[addr[12:2]];
    end
endmodule

`default_nettype wire
