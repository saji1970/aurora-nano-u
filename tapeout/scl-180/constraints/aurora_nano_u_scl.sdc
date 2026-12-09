# Aurora-Nano-U timing constraints for SCL 180 nm (Genus / Innovus / Tempus).
# 40 MHz core clock from the clk pad. Pad pin names (Y, A) follow the
# placeholder pads in rtl/aurora_nano_u_scl_chip.v: change them to the SCL
# I/O cell pin names when the placeholders are swapped for real pads.
set clk_period 25.0

create_clock -name clk_core -period $clk_period -waveform [list 0 [expr {$clk_period / 2.0}]] \
  [get_pins u_pad_clk/Y]
create_clock -name vclk_core -period $clk_period
set_clock_uncertainty 0.5  [get_clocks clk_core]
set_clock_transition  0.3  [get_clocks clk_core]

# SPI and reset are asynchronous to clk and are synchronised inside the core
# (2-3 flip-flop synchronisers), so their pad-to-core paths are not timed.
set async_inputs [get_ports {rst_n_PAD spi_sck_PAD spi_cs_n_PAD spi_mosi_PAD}]
set_input_delay 5.0 -clock vclk_core $async_inputs
set_false_path -from $async_inputs

set outputs [get_ports {spi_miso_PAD irq_done_PAD busy_PAD}]
set_output_delay 5.0 -clock vclk_core $outputs
set_load 5.0 $outputs   ;# pF, package + PCB trace + host input

set_max_fanout 16 [current_design]
set_max_transition 2.0 [current_design]
