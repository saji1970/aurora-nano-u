// The recording lamp and the check that it burns. `sense` comes from outside: a comparator on the lamp's current
// or a light sensor beside it. Two things must be seen: low while the lamp is off (so the pin is not simply
// tied high) and high while it is on. Taking the lamp out, or cutting its wire, ends recording.
// Someone who rebuilds the glasses with a circuit that imitates the lamp can still get past this.
`default_nettype none
module g1e_lamp #(parameter int HOLD = 24, parameter int SETTLE = 14) ( // lamp stays on 2^HOLD clocks longer: 0.35 s, a blink one can see
    input  wire  clk, input wire rst_n,
    input  wire  recording, input wire sense_pin,
    output logic lamp,                                              // to the lamp's driver
    output wire  lit,
    output wire  works                                              // it was dark when it had to be dark
);
    logic [1:0]      s;
    logic [HOLD-1:0] more;
    logic [SETTLE:0] off;
    logic            dark;
    assign lit = lamp && s[1] && dark; assign works = dark;
    always_ff @(posedge clk) begin
        s <= {s[0], sense_pin};
        if (!rst_n) begin lamp <= 1'b0; more <= '0; off <= '0; dark <= 1'b0; s <= '0; end
        else begin
            lamp <= recording || more != '0;
            more <= recording ? '1 : more != '0 ? more - 1'b1 : more;
            off  <= recording || lamp ? '0 : off[SETTLE] ? off : off + 1'b1;
            if (off[SETTLE]) dark <= !s[1];
        end
    end
endmodule
`default_nettype wire
