// Stand-in for the factory's one-time memory: 256 bits, burnt once before the chip is sold.
// An empty one is all zeros, which no detector has as its fingerprint, so an unfinished chip does nothing.
`default_nettype none
module g1e_fuses (output wire [255:0] hash);
    logic [31:0] f [0:7]; string name;
    initial begin for (int i = 0; i < 8; i++) f[i] = 0; if ($value$plusargs("fuses=%s", name)) $readmemh(name, f); end
    for (genvar i = 0; i < 8; i++) assign hash[32*i +: 32] = f[i];
endmodule
`default_nettype wire
