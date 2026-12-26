# Aurora G1-5G system island (rtl/aurora_g1_soc.v), revision 0. Units: ns.
# Target for a 6 nm-class library. The memories in the modem and NPU become compiled macros first.
#
# One clock today: 122.88 MHz, 16 x the 7.68 Msps 5G sample rate. The full chip has more clocks
# (see the clock plan in the design package).
create_clock -name sys_clk -period 8.138 [get_ports clk]
set_clock_uncertainty -setup 0.15 [get_clocks sys_clk]
set_clock_uncertainty -hold  0.05 [get_clocks sys_clk]
set_clock_transition 0.10 [get_clocks sys_clk]

# reset is synchronised outside this block
set_input_delay 2.0 -clock sys_clk [get_ports rst_n]

# memory controller port and RF samples are on-chip neighbours: a third of the clock each way
set_input_delay  2.7 -clock sys_clk [get_ports {mem_ack mem_rdata[*] rf_valid rf_i[*] rf_q[*] bb_pwr_good}]
set_output_delay 2.7 -clock sys_clk [get_ports {mem_req mem_addr[*] mem_we mem_be[*] mem_wdata[*] bb_pwr_req bb_clk_en bb_rst_n bb_iso}]

# byte-side console and system outputs
set_input_delay  2.7 -clock sys_clk [get_ports {uart_tx_ready uart_rx_valid uart_rx_data[*]}]
set_output_delay 2.7 -clock sys_clk [get_ports {uart_tx_valid uart_tx_data[*] uart_divisor[*] poweroff reboot sys_code[*]}]

# slow pins: GPIO is static to this clock, I2S and PDM run at a few MHz from clk itself
set_false_path -from [get_ports gpio_in[*]]
set_false_path -to   [get_ports {gpio_out[*] dbg_retire dbg_pc[*]}]
set_input_delay  2.7 -clock sys_clk [get_ports pdm_dat]
set_output_delay 2.7 -clock sys_clk [get_ports {i2s_bclk i2s_lrclk i2s_sdo pdm_clk}]

set_max_fanout 32 [current_design]
