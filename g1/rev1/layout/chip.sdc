# The whole chip, seen from its pins. One 48 MHz clock.
set period 20.833
create_clock -name clk  -period $period [get_ports CLK48]
create_clock -name rwds -period $period [get_ports MEM_RWDS]
create_clock -name tck  -period 100 [get_ports JTAG_TCK]
set_clock_uncertainty -setup 0.25 [all_clocks]
set_clock_uncertainty -hold 0.10 [all_clocks]
set_clock_transition 0.5 [all_clocks]
set_clock_groups -asynchronous -group clk -group rwds -group tck
# Storage, SD card and projector work with a clock that the chip sends them, at most half as
# fast as its own. Their answer has two clocks: 17 ns until our clock edge is outside and 14 ns
# in the eMMC chip. Everything else that comes in passes two flip-flops
set answers [get_ports {EMMC_CMD EMMC_D* DISP_D0 DISP_D1 DISP_D2 DISP_D3 SD_MISO SPI_MISO}]
set_input_delay 32 -clock clk $answers
set_multicycle_path 2 -setup -from $answers
set_multicycle_path 1 -hold -from $answers
source $::env(REV1)/layout/ram_delay.sdc
ram_delay 12
source $::env(REV1)/layout/rambus.sdc
set_input_delay 20 -clock tck [get_ports {JTAG_TMS JTAG_TDI}]
set_false_path -from [get_ports {RST_N BOOT* KEY_* GPIO* I2C_* CAM_* TOUCH_INT GYRO_INT POWER_INT MODEM_* USB_* CON_RX MIC_DAT DISP_TE JTAG_TRST_N}]
# These change at most every second clock, together with the clock that goes with them
set beside [get_ports {EMMC_CMD EMMC_D* EMMC_CLK DISP_D* DISP_SCK DISP_CS_N SD_* SPI_SCK SPI_MOSI SPI_CS_N USB_* SPK_* MIC_CLK CAM_XCLK}]
set_output_delay 14 -clock clk $beside
set_multicycle_path 2 -setup -to $beside
set_multicycle_path 1 -hold -to $beside
# The RAM's data leaves with the clock that the chip sends beside it. What counts is the
# difference between the two, which layout/timing.tcl measures. Here: the data registers must be
# ready before the clock chooses them at the last gate, which is seen at the pin about 8 ns later
set_output_delay -max -8 -clock clk [get_ports {MEM_DQ* MEM_RWDS* MEM_CS*}]
set_output_delay -min 0 -clock clk [get_ports {MEM_DQ* MEM_RWDS* MEM_CS*}]
set_false_path -to [get_ports MEM_CK*]
set_output_delay 20 -clock tck [get_ports JTAG_TDO]
set_false_path -to [get_ports {POWER_OFF CON_TX MODEM_* CAM_RST_N CAM_PWR_EN CAM_S* I2C_* GPIO* DISP_RST_N SPK_EN MEM_RST_N EMMC_RST_N}]
set_load 15 [all_outputs]
