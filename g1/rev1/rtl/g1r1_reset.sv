// Aurora G1 rev 1: a clean start at power-on.
//
// The board should hold RST_N low until the supply is good, and again when it drops. But a
// chip must not depend on that alone: if RST_N is already high when the supply comes up, or
// the 48 MHz oscillator starts late, nothing has reset the flip-flops and the CPU starts from
// random state. This block makes the reset inside the chip, from logic alone (IHP's kit has
// no analog power-on cell):
//
//   * A counter is kept three times, in three different codes, each in a module of its own:
//     synthesis would otherwise find out that one copy tells the same as another, and leave it
//     out. Flip-flops that wake up with random values do not agree (one chance in four thousand
//     million), and then the counter starts at zero. The chip stays in reset until it has
//     counted to the end: 65,536 clocks, 1.4 ms. So the clock must be running before anything
//     else happens, and a pin that bounces is waited out.
//   * The three copies are compared for as long as the chip runs. If a dip in the supply is
//     deep enough to flip one of these bits, the chip starts again. That is a safety net, not
//     a replacement for the board's voltage supervisor.
//
// RST_N low resets at once, also without a clock.
`default_nettype none

(* keep_hierarchy *) module g1r1_reset_count #(
    parameter int BITS = 16, CODE = 0         // how the number is kept: 0 as it is, 1 inverted, 2 rotated and mixed
) (
    input  wire             clk, clear, up,
    output wire  [BITS-1:0] n
);
    localparam logic [BITS-1:0] MIX = BITS'(16'hA5C3);
    (* keep *) logic [BITS-1:0] q;            // no reset on purpose, see above
    wire [BITS-1:0] m = q ^ MIX, next = clear ? '0 : n + BITS'(up);
    assign n = CODE == 0 ? q : CODE == 1 ? ~q : {m[BITS-2:0], m[BITS-1]};
    always_ff @(posedge clk) q <= CODE == 0 ? next : CODE == 1 ? ~next : {next[0], next[BITS-1:1]} ^ MIX;
endmodule

module g1r1_reset #(
    parameter int BITS = 16                   // 2^BITS clocks of reset
) (
    input  wire  clk,
    input  wire  pin_n,                       // RST_N
    input  wire  hold,                        // stay in reset, from the test port
    output wire  rst_n,                       // to the chip: starts at once, ends with the clock
    output wire  alive                        // low for a clock or more after power-on; the pin does not change it
);
    logic [1:0]      pin_s, rst_s, hold_s;
    logic            agree;
    wire [BITS-1:0]  n, n_inv, n_mix;
    wire             good = (n_inv == n) && (n_mix == n);
    wire             run  = pin_s[1] && !hold_s[1];
    wire             clear = !good || !run, up = n != '1;
    g1r1_reset_count #(BITS, 0) u_plain (.clk, .clear, .up, .n);
    g1r1_reset_count #(BITS, 1) u_inv   (.clk, .clear, .up, .n(n_inv));
    g1r1_reset_count #(BITS, 2) u_mix   (.clk, .clear, .up, .n(n_mix));

    always_ff @(posedge clk or negedge pin_n)
        if (!pin_n) pin_s <= 2'b00;
        else        pin_s <= {pin_s[0], 1'b1};
    always_ff @(posedge clk) begin
        hold_s <= {hold_s[0], hold};
        agree  <= good;
    end
    always_ff @(posedge clk or negedge pin_n)
        if (!pin_n) rst_s <= 2'b00;
        else        rst_s <= {rst_s[0], good && run && (n == '1)};
    assign rst_n = rst_s[1];
    assign alive = agree;
endmodule

`default_nettype wire
