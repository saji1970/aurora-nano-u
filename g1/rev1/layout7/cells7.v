// The cells of IHP's 130 nm kit that the design names itself, rebuilt from ASAP7 cells. So the
// design's Verilog is the same for both processes. Compare layout/ihp130_cells.v.

// One step of the RAM bus's adjustable delays (rtl/g1r1_hyperram.sv): about 45 ps in a typical chip, 90 in a
// slow one. 31 of them reach a quarter of the clock of the fastest speed the RAM chips take, 200 MHz
module sg13g2_dlygate4sd3_1 (input A, output X);
    (* keep *) HB4xp67_ASAP7_75t_R u_d (.A(A), .Y(X));
endmodule
module sg13g2_mux2_1 (input A0, input A1, input S, output X);
    assign X = S ? A1 : A0;
endmodule
// Ends of the factory test's wires, which layout/scan.tcl joins in 130 nm. Here they stay open
module sg13g2_buf_1 (input A, output X);
    (* keep *) BUFx2_ASAP7_75t_R u_b (.A(A), .Y(X));
endmodule
// One bit of the owner's key: a cell of its own, so that no logic depends on the value
module aurora_keybit (output Q);
    (* keep *) TIELOx1_ASAP7_75t_R u_k (.L(Q));
endmodule
