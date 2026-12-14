###############################################################################
# Created by write_sdc
###############################################################################
current_design aurora_nano_u_chip
###############################################################################
# Timing Constraints
###############################################################################
create_clock -name clk_core -period 20.0000 [get_pins {sg13g2_IOPad_clk/p2c}]
set_clock_transition 0.2500 [get_clocks {clk_core}]
set_clock_uncertainty -setup 0.2500 clk_core
set_clock_uncertainty -hold 0.1000 clk_core
set_propagated_clock [get_clocks {clk_core}]
create_clock -name vclk_core -period 20.0000 
set_clock_latency 0.4800 [get_clocks {vclk_core}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core}] -add_delay [get_ports {rst_n_PAD}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core}] -add_delay [get_ports {spi_cs_n_PAD}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core}] -add_delay [get_ports {spi_mosi_PAD}]
set_input_delay 5.0000 -clock [get_clocks {vclk_core}] -add_delay [get_ports {spi_sck_PAD}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core}] -add_delay [get_ports {busy_PAD}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core}] -add_delay [get_ports {irq_done_PAD}]
set_output_delay 5.0000 -clock [get_clocks {vclk_core}] -add_delay [get_ports {spi_miso_PAD}]
set_false_path\
    -from [list [get_ports {rst_n_PAD}]\
           [get_ports {spi_cs_n_PAD}]\
           [get_ports {spi_mosi_PAD}]\
           [get_ports {spi_sck_PAD}]]
###############################################################################
# Environment
###############################################################################
set_load -pin_load 5.0000 [get_ports {busy_PAD}]
set_load -pin_load 5.0000 [get_ports {clk_PAD}]
set_load -pin_load 5.0000 [get_ports {irq_done_PAD}]
set_load -pin_load 5.0000 [get_ports {rst_n_PAD}]
set_load -pin_load 5.0000 [get_ports {spi_cs_n_PAD}]
set_load -pin_load 5.0000 [get_ports {spi_miso_PAD}]
set_load -pin_load 5.0000 [get_ports {spi_mosi_PAD}]
set_load -pin_load 5.0000 [get_ports {spi_sck_PAD}]
set_driving_cell -lib_cell sg13g2_IOPadOut4mA -pin {pad} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {busy_PAD}]
set_driving_cell -lib_cell sg13g2_IOPadIn -pin {pad} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {clk_PAD}]
set_driving_cell -lib_cell sg13g2_IOPadOut4mA -pin {pad} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {irq_done_PAD}]
set_driving_cell -lib_cell sg13g2_IOPadIn -pin {pad} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {rst_n_PAD}]
set_driving_cell -lib_cell sg13g2_IOPadIn -pin {pad} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {spi_cs_n_PAD}]
set_driving_cell -lib_cell sg13g2_IOPadOut4mA -pin {pad} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {spi_miso_PAD}]
set_driving_cell -lib_cell sg13g2_IOPadIn -pin {pad} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {spi_mosi_PAD}]
set_driving_cell -lib_cell sg13g2_IOPadIn -pin {pad} -input_transition_rise 0.0000 -input_transition_fall 0.0000 [get_ports {spi_sck_PAD}]
###############################################################################
# Design Rules
###############################################################################
set_max_transition 3.0000 [current_design]
set_max_capacitance 0.5000 [current_design]
set_max_fanout 8.0000 [current_design]
