# The whole chip, seen from its pins. One 48 MHz clock.
set period 20.833
create_clock -name clk  -period $period [get_ports CLK48]
create_clock -name rwds -period $period [get_ports MEM_RWDS]
create_clock -name tck  -period 100 [get_ports JTAG_TCK]
set_clock_uncertainty -setup 0.25 [all_clocks]
set_clock_uncertainty -hold 0.10 [all_clocks]
set_clock_transition 0.5 [all_clocks]
set_clock_groups -asynchronous -group clk -group rwds -group tck
# Answers of storage, SD card and projector come after their clock, which the chip makes;
# everything else that comes in passes two flip-flops
set fast_in [get_ports {EMMC_CMD EMMC_D* DISP_D0 DISP_D1 DISP_D2 DISP_D3 SD_MISO}]
set_input_delay 6 -clock clk $fast_in
set_input_delay 2 -clock rwds [get_ports MEM_DQ*]
set_input_delay 20 -clock tck [get_ports {JTAG_TMS JTAG_TDI}]
set_false_path -from [get_ports {RST_N BOOT* KEY_* GPIO* I2C_* CAM_* TOUCH_INT GYRO_INT POWER_INT MODEM_* USB_* CON_RX MIC_DAT DISP_TE JTAG_TRST_N}]
set_output_delay 4 -clock clk [get_ports {EMMC_CMD EMMC_D* EMMC_CLK DISP_D* DISP_SCK DISP_CS_N SD_* MEM_CS* MEM_DQ* MEM_RWDS* USB_* SPK_* MIC_CLK CAM_XCLK}]
set_output_delay 20 -clock tck [get_ports JTAG_TDO]
set_false_path -to [get_ports {POWER_OFF CON_TX MODEM_* CAM_RST_N CAM_PWR_EN CAM_S* I2C_* GPIO* DISP_RST_N SPK_EN MEM_RST_N EMMC_RST_N}]
set_load 15 [all_outputs]
