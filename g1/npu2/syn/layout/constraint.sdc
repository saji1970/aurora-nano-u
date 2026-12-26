current_design g1_npu2
create_clock -name clk -period 20 [get_ports clk]
set_input_delay 6 -clock clk [all_inputs -no_clocks]
set_output_delay 6 -clock clk [all_outputs]
set_clock_uncertainty 0.2 [get_clocks clk]
