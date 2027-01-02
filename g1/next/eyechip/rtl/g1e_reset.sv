// A clean start at power-on, from logic alone. Same idea as g1/rev1/rtl/g1r1_reset.sv: a counter is kept
// three times in three codes; flip-flops that wake up at random do not agree, and then it starts at zero.
// There the synthesis tool saw that two copies are always equal and kept only one. Here every copy is a module
// of its own that must not be dissolved; synth.sh counts the flip-flops afterwards.
`default_nettype none
(* keep_hierarchy *) module g1e_copy #(parameter int BITS = 16, parameter logic [BITS-1:0] RESET = '0) (
    input wire clk, input wire clear, input wire [BITS-1:0] d, output logic [BITS-1:0] q
);
    always_ff @(posedge clk) q <= clear ? RESET : d;          // no reset at power-on on purpose
endmodule

module g1e_reset #(parameter int BITS = 16) (                  // 2^BITS clocks of reset, 1.4 ms
    input wire clk, input wire pin_n, output wire rst_n
);
    localparam logic [BITS-1:0] MIX = BITS'(16'hA5C3);
    logic [1:0]     pin_s, rst_s;
    wire [BITS-1:0] n, n_inv, n_mix;
    wire [BITS-1:0] next = n == '1 ? n : n + 1'b1;
    wire            good = (n_inv == ~n) && (n_mix == ({n[0], n[BITS-1:1]} ^ MIX));
    wire            clear = !good || !pin_s[1];
    g1e_copy #(.BITS(BITS), .RESET('0))  u_a (.clk, .clear, .d(next), .q(n));
    g1e_copy #(.BITS(BITS), .RESET('1))  u_b (.clk, .clear, .d(~next), .q(n_inv));
    g1e_copy #(.BITS(BITS), .RESET(MIX)) u_c (.clk, .clear, .d({next[0], next[BITS-1:1]} ^ MIX), .q(n_mix));
    always_ff @(posedge clk or negedge pin_n) if (!pin_n) pin_s <= 2'b00; else pin_s <= {pin_s[0], 1'b1};
    always_ff @(posedge clk or negedge pin_n) if (!pin_n) rst_s <= 2'b00; else rst_s <= {rst_s[0], !clear && n == '1};
    assign rst_n = rst_s[1];
endmodule
`default_nettype wire
