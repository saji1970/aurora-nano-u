// Stand-ins for IHP's SG13G2 pads in the simulation of the whole chip (sim/g1r1_chip_top.sv).
// The supply pads do nothing here. The layout uses the real cells.
`default_nettype none
module sg13g2_IOPadIn (input wire pad, output wire p2c);
    assign p2c = pad;
endmodule
module sg13g2_IOPadOut4mA (output wire pad, input wire c2p);
    assign pad = c2p;
endmodule
module sg13g2_IOPadTriOut4mA (output wire pad, input wire c2p, input wire c2p_en);
    assign pad = c2p_en ? c2p : 1'bz;
endmodule
module sg13g2_IOPadInOut4mA (inout wire pad, input wire c2p, input wire c2p_en, output wire p2c);
    assign pad = c2p_en ? c2p : 1'bz;
    assign p2c = pad;
endmodule
module sg13g2_IOPadOut16mA (output wire pad, input wire c2p);
    assign pad = c2p;
endmodule
module sg13g2_IOPadTriOut16mA (output wire pad, input wire c2p, input wire c2p_en);
    assign pad = c2p_en ? c2p : 1'bz;
endmodule
module sg13g2_IOPadInOut16mA (inout wire pad, input wire c2p, input wire c2p_en, output wire p2c);
    assign pad = c2p_en ? c2p : 1'bz;
    assign p2c = pad;
endmodule
module sg13g2_IOPadOut30mA (output wire pad, input wire c2p);
    assign pad = c2p;
endmodule
module sg13g2_IOPadTriOut30mA (output wire pad, input wire c2p, input wire c2p_en);
    assign pad = c2p_en ? c2p : 1'bz;
endmodule
module sg13g2_IOPadInOut30mA (inout wire pad, input wire c2p, input wire c2p_en, output wire p2c);
    assign pad = c2p_en ? c2p : 1'bz;
    assign p2c = pad;
endmodule
module sg13g2_IOPadIOVdd ();
endmodule
module sg13g2_IOPadIOVss ();
endmodule
module sg13g2_IOPadVdd ();
endmodule
module sg13g2_IOPadVss ();
endmodule
`default_nettype wire
