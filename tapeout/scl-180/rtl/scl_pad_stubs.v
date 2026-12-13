// Behavioural placeholders for the SCL 180 nm I/O cells, for simulation only.
// Do NOT synthesize these: replace them with the real SCL I/O cells (see the
// header of aurora_nano_u_scl_chip.v) once the PDK is available.
`default_nettype none
module scl_pad_in  (inout wire PAD, output wire Y); assign Y = PAD; endmodule
module scl_pad_out (inout wire PAD, input  wire A); assign PAD = A; endmodule
module scl_pad_vdd   (); endmodule
module scl_pad_vss   (); endmodule
module scl_pad_iovdd (); endmodule
module scl_pad_iovss (); endmodule
`default_nettype wire
