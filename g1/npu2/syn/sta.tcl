# Speed of the synthesized NPU2, slow corner (1.08 V, 125 C), without wires.
# Hold buffers and wire delay come with the layout: allow a third more.
set L $::env(IHP_PDK)/ihp-sg13g2/libs.ref
set c [expr {[info exists ::env(CORNER)] ? $::env(CORNER) : "slow_1p08V_125C"}]
read_liberty $L/sg13g2_stdcell/lib/sg13g2_stdcell_$c.lib
read_liberty $L/sg13g2_sram/lib/RM_IHPSG13_1P_2048x64_c2_bm_bist_$c.lib
read_liberty $L/sg13g2_sram/lib/RM_IHPSG13_1P_64x64_c2_bm_bist_$c.lib
set F /OpenROAD-flow-scripts/flow/platforms/ihp-sg13g2/lef
foreach f "$F/sg13g2_tech.lef $F/sg13g2_stdcell.lef [glob $L/sg13g2_sram/lef/RM_IHPSG13_1P_2048x64*.lef $L/sg13g2_sram/lef/RM_IHPSG13_1P_64x64*.lef]" { read_lef $f }
read_verilog $::env(OUT)/npu2.v
link_design g1_npu2
create_clock -name clk -period 20 [get_ports clk]
set_input_delay 6 -clock clk [delete_from_list [all_inputs] [get_ports clk]]
set_output_delay 6 -clock clk [all_outputs]
report_checks -path_delay max
report_worst_slack -max
puts "fmax without wires: [format %.0f [expr {1000.0 / (20 - [worst_slack -max])}]] MHz"
