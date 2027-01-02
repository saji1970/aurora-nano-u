// Aurora G1 rev 1: what the owner of the chip decides last. 3,072 bits of the public signing key
// (the modulus, lowest word first) and one bit that keeps the debug port open.
//
// They sit apart from the boot ROM, so that no other part of the chip depends on them. In the
// layout every bit is a small cell of our own, aurora_keybit, that offers both a one and a zero;
// one contact per bit chooses (layout/key.py). Another key changes contacts, never a gate or a
// wire. A layout without the contacts is no working chip. In simulation the bits come from
// build/boot_key.hex: 96 words of key, then the debug bit.
`default_nettype none

module g1r1_key #(
    parameter KEY_FILE = "boot_key.hex"
) (
    input  wire  [6:0]  word,
    output logic [31:0] data,
    output wire         debug_open            // 1: debug port always open, for trial chips only. Software must be signed all the same
);
    localparam int N = 96 * 32 + 1;
    wire [N-1:0] k;
`ifdef AURORA_IHP130
    for (genvar i = 0; i < N; i++) begin : g_key
        (* keep *) aurora_keybit u_bit (.Q(k[i]));
    end
`else
    logic [31:0] w [0:96];
    initial $readmemh(KEY_FILE, w);
    for (genvar i = 0; i < N; i++) begin : g_key
        assign k[i] = w[i / 32][i % 32];
    end
`endif
    always_comb begin
        data = '0;
        for (int i = 0; i < 96; i++) if (word == 7'(i)) data = k[32*i +: 32];
    end
    assign debug_open = k[N-1];
endmodule

`default_nettype wire
