# Rev 1's one clock, 48 MHz, to be reached in the slow corner. The same margins as in rev 1's layout.
set period 20.833
create_clock -name clk -period $period [get_ports clock]
set_clock_uncertainty -setup 0.25 [all_clocks]
set_clock_uncertainty -hold 0.10 [all_clocks]
set_clock_transition 0.25 [all_clocks]
set data_in [list]
foreach p [all_inputs] { if {[get_property $p full_name] ne "clock"} { lappend data_in $p } }
set_input_delay  [expr {$period * 0.2}] -clock clk $data_in
set_output_delay [expr {$period * 0.2}] -clock clk [all_outputs]
set_driving_cell -lib_cell sg13g2_buf_4 [all_inputs]
set_load 0.1 [all_outputs]
