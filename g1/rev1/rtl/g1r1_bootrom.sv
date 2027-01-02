// Aurora G1 rev 1: boot ROM, 8 KB, on the 32-bit device bus. The last 384 bytes are the public
// key of the owner (g1r1_key.sv), the rest is the same in every chip.
`default_nettype none

module g1r1_bootrom #(
    parameter INIT_FILE = "bootrom.hex"
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req,
    input  wire  [31:0] addr,
    output wire  [6:0]  key_word,
    input  wire  [31:0] key_data,
    output logic        ack,
    output logic [31:0] rdata
);
    logic [31:0] rom [0:2047];
    initial $readmemh(INIT_FILE, rom);
    assign key_word = 7'(addr[12:2] - 11'd1952);
    always_ff @(posedge clk) begin
        ack   <= rst_n && req && !ack;
        rdata <= (addr[12:2] >= 11'd1952) ? key_data : rom[addr[12:2]];
    end
endmodule

`default_nettype wire
