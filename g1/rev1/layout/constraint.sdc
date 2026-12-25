# 50 MHz, the speed the design is tested at
set period 20.0
create_clock -name clk -period $period [get_ports clk]
create_clock -name usb_clk -period 20.833 [get_ports usb_clk]
create_clock -name rwds -period $period [get_ports ram_rwds_i]
set_clock_uncertainty -setup 0.25 [all_clocks]
set_clock_uncertainty -hold 0.10 [all_clocks]
set_clock_transition 0.25 [all_clocks]
set_clock_groups -asynchronous -group clk -group usb_clk -group rwds
set data_in [list]
foreach p [all_inputs] { if {[lsearch {clk usb_clk ram_rwds_i} [get_property $p full_name]] < 0} { lappend data_in $p } }
set_input_delay  [expr {$period * 0.2}] -clock clk $data_in
set_output_delay [expr {$period * 0.2}] -clock clk [all_outputs]
set_driving_cell -lib_cell sg13g2_buf_4 [all_inputs]
set_load 0.1 [all_outputs]
