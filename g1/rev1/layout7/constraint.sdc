# Times in ps. The whole chip has one clock; USB needs 48 MHz and has its own input here
set period [expr {[info exists ::env(PERIOD)] ? $::env(PERIOD) : 1800}]
create_clock -name clk     -period $period [get_ports clk]
create_clock -name usb_clk -period 20833   [get_ports usb_clk]
create_clock -name rwds    -period 5000    [get_ports ram_rwds_i]
create_clock -name tck     -period 100000  [get_ports jtag_tck]
set_clock_uncertainty -setup 20 [all_clocks]
set_clock_uncertainty -hold 5 [all_clocks]
set_clock_groups -asynchronous -group clk -group usb_clk -group rwds -group tck
set data_in [list]
foreach p [all_inputs] { if {[lsearch {clk usb_clk ram_rwds_i jtag_tck} [get_property $p full_name]] < 0} { lappend data_in $p } }
# The pins are far slower than the core can be (pads, other chips): leave them out of the speed
set_input_delay 0 -clock clk $data_in
set_output_delay 0 -clock clk [all_outputs]
set_false_path -from $data_in
set_false_path -to [all_outputs]
set_driving_cell -lib_cell BUFx4_ASAP7_75t_R [all_inputs]
set_load 5 [all_outputs]
