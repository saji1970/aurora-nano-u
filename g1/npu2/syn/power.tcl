# Power of the synthesized NPU2 from simulated activity: typical corner, 1.2 V,
# 25 C, 50 MHz. ODB=file: use the placed design from syn/layout.sh (after the clock
# tree) with estimated wires; without it there are no wires and no clock tree.
#   VCD=file from build/npu2sim-gates
set L $::env(IHP_PDK)/ihp-sg13g2/libs.ref
set F /OpenROAD-flow-scripts/flow/platforms/ihp-sg13g2/lef
foreach f "$F/sg13g2_tech.lef $F/sg13g2_stdcell.lef [glob $L/sg13g2_sram/lef/RM_IHPSG13_1P_2048x64*.lef $L/sg13g2_sram/lef/RM_IHPSG13_1P_64x64*.lef]" { read_lef $f }
foreach f "$L/sg13g2_stdcell/lib/sg13g2_stdcell_typ_1p20V_25C.lib [glob $L/sg13g2_sram/lib/RM_IHPSG13_1P_2048x64*typ*.lib $L/sg13g2_sram/lib/RM_IHPSG13_1P_64x64*typ*.lib]" { read_liberty $f }
if {[info exists ::env(ODB)] && $::env(ODB) ne ""} { read_db $::env(ODB) } else { read_verilog $::env(OUT)/npu2.v; link_design g1_npu2 }
create_clock -name clk -period 20 [get_ports clk]
if {[info exists ::env(ODB)] && $::env(ODB) ne ""} {
    # placed design: wire loads estimated from the placement, real clock tree
    source /OpenROAD-flow-scripts/flow/platforms/ihp-sg13g2/setRC.tcl
    estimate_parasitics -placement; set_propagated_clock [all_clocks]
}
foreach v $::env(VCD) { puts "== $v"; read_vcd -scope TOP/npu2_sim_top/u_npu $v; report_activity_annotation; report_power }
