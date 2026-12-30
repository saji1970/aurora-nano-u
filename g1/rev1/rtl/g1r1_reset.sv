// Aurora G1 rev 1: a clean start at power-on.
//
// The board should hold RST_N low until the supply is good, and again when it drops. But a
// chip must not depend on that alone: if RST_N is already high when the supply comes up, or
// the 48 MHz oscillator starts late, nothing has reset the flip-flops and the CPU starts from
// random state. This block makes the reset inside the chip, from logic alone (IHP's kit has
// no analog power-on cell):
//
//   * A counter is kept three times, in three different codes. Flip-flops that wake up with
//     random values do not agree (one chance in four thousand million), and then the counter
//     starts at zero. The chip stays in reset until it has counted to the end: 65,536 clocks,
//     1.4 ms. So the clock must be running before anything else happens, and a pin that
//     bounces is waited out.
//   * The three copies are compared for as long as the chip runs. If a dip in the supply is
//     deep enough to flip one of these bits, the chip starts again. That is a safety net, not
//     a replacement for the board's voltage supervisor.
//
// RST_N low resets at once, also without a clock.
`default_nettype none

module g1r1_reset #(
    parameter int BITS = 16                   // 2^BITS clocks of reset
) (
    input  wire  clk,
    input  wire  pin_n,                       // RST_N
    input  wire  hold,                        // stay in reset, from the test port
    output wire  rst_n,                       // to the chip: starts at once, ends with the clock
    output wire  alive                        // low for a clock or more after power-on; the pin does not change it
);
    localparam logic [BITS-1:0] MIX = BITS'(16'hA5C3);
    logic [1:0]      pin_s, rst_s, hold_s;
    logic [BITS-1:0] n, n_inv, n_mix;         // no reset on purpose, see above
    logic            agree;
    wire [BITS-1:0]  next = n + 1'b1;
    wire             good = (n_inv == ~n) && (n_mix == ({n[0], n[BITS-1:1]} ^ MIX));
    wire             run  = pin_s[1] && !hold_s[1];

    always_ff @(posedge clk or negedge pin_n)
        if (!pin_n) pin_s <= 2'b00;
        else        pin_s <= {pin_s[0], 1'b1};
    always_ff @(posedge clk) begin
        hold_s <= {hold_s[0], hold};
        agree  <= good;
        if (!good || !run) begin n <= '0; n_inv <= '1; n_mix <= MIX; end
        else if (n != '1)  begin n <= next; n_inv <= ~next; n_mix <= {next[0], next[BITS-1:1]} ^ MIX; end
    end
    always_ff @(posedge clk or negedge pin_n)
        if (!pin_n) rst_s <= 2'b00;
        else        rst_s <= {rst_s[0], good && run && (n == '1)};
    assign rst_n = rst_s[1];
    assign alive = agree;
endmodule

`default_nettype wire
