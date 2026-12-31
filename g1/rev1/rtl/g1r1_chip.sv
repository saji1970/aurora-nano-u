// Aurora G1 rev 1: the whole chip, from bond pad to bond pad. The design
// (aurora_g1r1_soc) inside a ring of IHP's open SG13G2 pads, the serial lines of the two
// UARTs, two flip-flops for every camera signal, the power-on reset (g1r1_reset.sv) and the
// test after manufacture (g1r1_selftest.sv).
//
// The pins are the balls of docs/pins.csv, by the same names (tools/pinmap.py --check
// compares them). The RAM bus has two pads side by side on each signal, _B is the second,
// because one pad is too weak at 1.8 V (docs/package.md); both go to the same ball.
// The pads have no pull-ups: those are on the board.
`default_nettype none

module g1r1_chip #(
    parameter BOOTROM_FILE = "bootrom.hex"
) (
`ifdef AURORA_SIM_PADS
    input  wire ram_phase,                    // simulation only, see g1r1_quarter_delay
`endif
    inout  wire MEM_DQ0, MEM_DQ0_B,
    inout  wire MEM_DQ1, MEM_DQ1_B,
    inout  wire MEM_DQ2, MEM_DQ2_B,
    inout  wire MEM_DQ3, MEM_DQ3_B,
    inout  wire MEM_DQ4, MEM_DQ4_B,
    inout  wire MEM_DQ5, MEM_DQ5_B,
    inout  wire MEM_DQ6, MEM_DQ6_B,
    inout  wire MEM_DQ7, MEM_DQ7_B,
    inout  wire MEM_RWDS, MEM_RWDS_B,
    output wire MEM_CK, MEM_CK_B,
    output wire MEM_CK_N, MEM_CK_N_B,
    output wire MEM_CS0_N,
    output wire MEM_CS1_N,
    output wire MEM_RST_N,
    output wire EMMC_CLK,
    inout  wire EMMC_CMD,
    inout  wire EMMC_D0,
    inout  wire EMMC_D1,
    inout  wire EMMC_D2,
    inout  wire EMMC_D3,
    inout  wire EMMC_D4,
    inout  wire EMMC_D5,
    inout  wire EMMC_D6,
    inout  wire EMMC_D7,
    output wire EMMC_RST_N,
    output wire MODEM_TX,
    input  wire MODEM_RX,
    output wire MODEM_RTS_N,
    input  wire MODEM_CTS_N,
    output wire MODEM_DTR_N,
    input  wire MODEM_RI_N,
    input  wire MODEM_STATUS,
    output wire MODEM_PWRKEY,
    output wire MODEM_RESET,
    inout  wire USB_DP,
    inout  wire USB_DM,
    input  wire CAM_PCLK,
    input  wire CAM_VSYNC,
    input  wire CAM_HREF,
    input  wire CAM_D0,
    input  wire CAM_D1,
    input  wire CAM_D2,
    input  wire CAM_D3,
    input  wire CAM_D4,
    input  wire CAM_D5,
    input  wire CAM_D6,
    input  wire CAM_D7,
    output wire CAM_XCLK,
    output wire CAM_RST_N,
    output wire CAM_PWR_EN,
    inout  wire CAM_SCL,
    inout  wire CAM_SDA,
    output wire DISP_SCK,
    output wire DISP_CS_N,
    inout  wire DISP_D0,
    inout  wire DISP_D1,
    inout  wire DISP_D2,
    inout  wire DISP_D3,
    output wire DISP_D4,
    output wire DISP_D5,
    output wire DISP_D6,
    output wire DISP_D7,
    output wire DISP_D8,
    output wire DISP_D9,
    output wire DISP_D10,
    output wire DISP_D11,
    output wire DISP_D12,
    output wire DISP_D13,
    output wire DISP_D14,
    output wire DISP_D15,
    output wire DISP_D16,
    output wire DISP_D17,
    output wire DISP_RST_N,
    input  wire DISP_TE,
    output wire MIC_CLK,
    input  wire MIC_DAT,
    input  wire CLK48,
    input  wire RST_N,
    output wire POWER_OFF,
    input  wire BOOT0,
    input  wire BOOT1,
    input  wire KEY_POWER_N,
    input  wire KEY_VOL_UP_N,
    input  wire KEY_VOL_DOWN_N,
    input  wire KEY_HOME_N,
    input  wire KEY_BACK_N,
    input  wire KEY_ENTER_N,
    output wire SD_SCK,
    output wire SD_MOSI,
    input  wire SD_MISO,
    output wire SD_CS_N,
    output wire SPI_SCK,
    output wire SPI_MOSI,
    input  wire SPI_MISO,
    output wire SPI_CS_N,
    output wire CON_TX,
    input  wire CON_RX,
    input  wire JTAG_TCK,
    input  wire JTAG_TMS,
    input  wire JTAG_TDI,
    output wire JTAG_TDO,
    input  wire JTAG_TRST_N,
    output wire SPK_BCLK,
    output wire SPK_LRCLK,
    output wire SPK_DAT,
    output wire SPK_EN,
    inout  wire I2C_SCL,
    inout  wire I2C_SDA,
    input  wire TOUCH_INT,
    input  wire GYRO_INT,
    input  wire POWER_INT,
    inout  wire GPIO25,
    inout  wire GPIO26,
    inout  wire GPIO27,
    inout  wire GPIO28,
    inout  wire GPIO29,
    inout  wire GPIO30
);
    // ------------------------------------------------------------ pads
    wire         clk_pin, rst_pin, con_txd, con_rxd, modem_txd, modem_rxd, modem_rts_n, modem_cts_n;
    wire         ram_rst_n, ram_ck, ram_ck_n, ram_dq_oe, ram_rwds_o, ram_rwds_oe, ram_rwds_i;
    wire  [1:0]  ram_cs_n;
    wire  [7:0]  ram_dq_o, ram_dq_i;
    wire         emmc_clk, emmc_rst_n, emmc_cmd_o, emmc_cmd_oe, emmc_cmd_i, emmc_dat_oe;
    wire  [7:0]  emmc_dat_o, emmc_dat_i;
    wire         usb_dp_o, usb_dp_oe, usb_dp_i, usb_dm_o, usb_dm_oe, usb_dm_i;
    wire         disp_sck, disp_cs_n;
    wire  [17:0] disp_d_o, disp_d_oe;
    wire  [3:0]  disp_d_i;
    wire         cam_xclk, pdm_clk, pdm_dat, i2s_bclk, i2s_lrclk, i2s_sdo;
    wire  [10:0] cam_a;                       // PCLK, VSYNC, HREF, D7..D0 as they arrive
    wire         sd_sck, sd_mosi, sd_miso, sd_cs_n, spi_sck, spi_mosi, spi_miso, spi_cs_n;
    wire         jtag_tck, jtag_tms, jtag_tdi, jtag_trst_n, jtag_tdo, jtag_tdo_oe, poweroff;
    wire  [31:0] gpio_out, gpio_oe, gpio_in;
    wire  [7:0]  slow_o;                      // console output and GPIO 13 to 19, or the scan chains
    // pins that are only outputs read back what they send; there is no pin 31
    assign gpio_in[19:13] = gpio_out[19:13];
    assign gpio_in[31]    = 1'b0;

    // VDDIO_MEM
    sg13g2_IOPadInOut30mA      pad_MEM_DQ0 (.pad(MEM_DQ0), .c2p(ram_dq_o[0]), .c2p_en(ram_dq_oe), .p2c(ram_dq_i[0]));
    sg13g2_IOPadTriOut30mA     pad_MEM_DQ0_B (.pad(MEM_DQ0_B), .c2p(ram_dq_o[0]), .c2p_en(ram_dq_oe));
    sg13g2_IOPadInOut30mA      pad_MEM_DQ1 (.pad(MEM_DQ1), .c2p(ram_dq_o[1]), .c2p_en(ram_dq_oe), .p2c(ram_dq_i[1]));
    sg13g2_IOPadTriOut30mA     pad_MEM_DQ1_B (.pad(MEM_DQ1_B), .c2p(ram_dq_o[1]), .c2p_en(ram_dq_oe));
    sg13g2_IOPadInOut30mA      pad_MEM_DQ2 (.pad(MEM_DQ2), .c2p(ram_dq_o[2]), .c2p_en(ram_dq_oe), .p2c(ram_dq_i[2]));
    sg13g2_IOPadTriOut30mA     pad_MEM_DQ2_B (.pad(MEM_DQ2_B), .c2p(ram_dq_o[2]), .c2p_en(ram_dq_oe));
    sg13g2_IOPadInOut30mA      pad_MEM_DQ3 (.pad(MEM_DQ3), .c2p(ram_dq_o[3]), .c2p_en(ram_dq_oe), .p2c(ram_dq_i[3]));
    sg13g2_IOPadTriOut30mA     pad_MEM_DQ3_B (.pad(MEM_DQ3_B), .c2p(ram_dq_o[3]), .c2p_en(ram_dq_oe));
    sg13g2_IOPadInOut30mA      pad_MEM_DQ4 (.pad(MEM_DQ4), .c2p(ram_dq_o[4]), .c2p_en(ram_dq_oe), .p2c(ram_dq_i[4]));
    sg13g2_IOPadTriOut30mA     pad_MEM_DQ4_B (.pad(MEM_DQ4_B), .c2p(ram_dq_o[4]), .c2p_en(ram_dq_oe));
    sg13g2_IOPadInOut30mA      pad_MEM_DQ5 (.pad(MEM_DQ5), .c2p(ram_dq_o[5]), .c2p_en(ram_dq_oe), .p2c(ram_dq_i[5]));
    sg13g2_IOPadTriOut30mA     pad_MEM_DQ5_B (.pad(MEM_DQ5_B), .c2p(ram_dq_o[5]), .c2p_en(ram_dq_oe));
    sg13g2_IOPadInOut30mA      pad_MEM_DQ6 (.pad(MEM_DQ6), .c2p(ram_dq_o[6]), .c2p_en(ram_dq_oe), .p2c(ram_dq_i[6]));
    sg13g2_IOPadTriOut30mA     pad_MEM_DQ6_B (.pad(MEM_DQ6_B), .c2p(ram_dq_o[6]), .c2p_en(ram_dq_oe));
    sg13g2_IOPadInOut30mA      pad_MEM_DQ7 (.pad(MEM_DQ7), .c2p(ram_dq_o[7]), .c2p_en(ram_dq_oe), .p2c(ram_dq_i[7]));
    sg13g2_IOPadTriOut30mA     pad_MEM_DQ7_B (.pad(MEM_DQ7_B), .c2p(ram_dq_o[7]), .c2p_en(ram_dq_oe));
    sg13g2_IOPadInOut30mA      pad_MEM_RWDS (.pad(MEM_RWDS), .c2p(ram_rwds_o), .c2p_en(ram_rwds_oe), .p2c(ram_rwds_i));
    sg13g2_IOPadTriOut30mA     pad_MEM_RWDS_B (.pad(MEM_RWDS_B), .c2p(ram_rwds_o), .c2p_en(ram_rwds_oe));
    sg13g2_IOPadOut30mA        pad_MEM_CK (.pad(MEM_CK), .c2p(ram_ck));
    sg13g2_IOPadOut30mA        pad_MEM_CK_B (.pad(MEM_CK_B), .c2p(ram_ck));
    sg13g2_IOPadOut30mA        pad_MEM_CK_N (.pad(MEM_CK_N), .c2p(ram_ck_n));
    sg13g2_IOPadOut30mA        pad_MEM_CK_N_B (.pad(MEM_CK_N_B), .c2p(ram_ck_n));
    sg13g2_IOPadOut16mA        pad_MEM_CS0_N (.pad(MEM_CS0_N), .c2p(ram_cs_n[0]));
    sg13g2_IOPadOut16mA        pad_MEM_CS1_N (.pad(MEM_CS1_N), .c2p(ram_cs_n[1]));
    sg13g2_IOPadOut16mA        pad_MEM_RST_N (.pad(MEM_RST_N), .c2p(ram_rst_n));

    // VDDIO_EMMC
    sg13g2_IOPadOut16mA        pad_EMMC_CLK (.pad(EMMC_CLK), .c2p(emmc_clk));
    sg13g2_IOPadInOut16mA      pad_EMMC_CMD (.pad(EMMC_CMD), .c2p(emmc_cmd_o), .c2p_en(emmc_cmd_oe), .p2c(emmc_cmd_i));
    sg13g2_IOPadInOut16mA      pad_EMMC_D0 (.pad(EMMC_D0), .c2p(emmc_dat_o[0]), .c2p_en(emmc_dat_oe), .p2c(emmc_dat_i[0]));
    sg13g2_IOPadInOut16mA      pad_EMMC_D1 (.pad(EMMC_D1), .c2p(emmc_dat_o[1]), .c2p_en(emmc_dat_oe), .p2c(emmc_dat_i[1]));
    sg13g2_IOPadInOut16mA      pad_EMMC_D2 (.pad(EMMC_D2), .c2p(emmc_dat_o[2]), .c2p_en(emmc_dat_oe), .p2c(emmc_dat_i[2]));
    sg13g2_IOPadInOut16mA      pad_EMMC_D3 (.pad(EMMC_D3), .c2p(emmc_dat_o[3]), .c2p_en(emmc_dat_oe), .p2c(emmc_dat_i[3]));
    sg13g2_IOPadInOut16mA      pad_EMMC_D4 (.pad(EMMC_D4), .c2p(emmc_dat_o[4]), .c2p_en(emmc_dat_oe), .p2c(emmc_dat_i[4]));
    sg13g2_IOPadInOut16mA      pad_EMMC_D5 (.pad(EMMC_D5), .c2p(emmc_dat_o[5]), .c2p_en(emmc_dat_oe), .p2c(emmc_dat_i[5]));
    sg13g2_IOPadInOut16mA      pad_EMMC_D6 (.pad(EMMC_D6), .c2p(emmc_dat_o[6]), .c2p_en(emmc_dat_oe), .p2c(emmc_dat_i[6]));
    sg13g2_IOPadInOut16mA      pad_EMMC_D7 (.pad(EMMC_D7), .c2p(emmc_dat_o[7]), .c2p_en(emmc_dat_oe), .p2c(emmc_dat_i[7]));
    sg13g2_IOPadOut4mA         pad_EMMC_RST_N (.pad(EMMC_RST_N), .c2p(emmc_rst_n));

    // VDDIO_MODEM
    sg13g2_IOPadOut4mA         pad_MODEM_TX (.pad(MODEM_TX), .c2p(modem_txd));
    sg13g2_IOPadIn             pad_MODEM_RX (.pad(MODEM_RX), .p2c(modem_rxd));
    sg13g2_IOPadOut4mA         pad_MODEM_RTS_N (.pad(MODEM_RTS_N), .c2p(modem_rts_n));
    sg13g2_IOPadIn             pad_MODEM_CTS_N (.pad(MODEM_CTS_N), .p2c(modem_cts_n));
    sg13g2_IOPadOut4mA         pad_MODEM_DTR_N (.pad(MODEM_DTR_N), .c2p(slow_o[0]));
    sg13g2_IOPadIn             pad_MODEM_RI_N (.pad(MODEM_RI_N), .p2c(gpio_in[12]));
    sg13g2_IOPadIn             pad_MODEM_STATUS (.pad(MODEM_STATUS), .p2c(gpio_in[11]));
    sg13g2_IOPadOut4mA         pad_MODEM_PWRKEY (.pad(MODEM_PWRKEY), .c2p(slow_o[1]));
    sg13g2_IOPadOut4mA         pad_MODEM_RESET (.pad(MODEM_RESET), .c2p(slow_o[2]));

    // VDD_USB
    sg13g2_IOPadInOut30mA      pad_USB_DP (.pad(USB_DP), .c2p(usb_dp_o), .c2p_en(usb_dp_oe), .p2c(usb_dp_i));
    sg13g2_IOPadInOut30mA      pad_USB_DM (.pad(USB_DM), .c2p(usb_dm_o), .c2p_en(usb_dm_oe), .p2c(usb_dm_i));

    // VDDIO_FRONT
    sg13g2_IOPadIn             pad_CAM_PCLK (.pad(CAM_PCLK), .p2c(cam_a[10]));
    sg13g2_IOPadIn             pad_CAM_VSYNC (.pad(CAM_VSYNC), .p2c(cam_a[9]));
    sg13g2_IOPadIn             pad_CAM_HREF (.pad(CAM_HREF), .p2c(cam_a[8]));
    sg13g2_IOPadIn             pad_CAM_D0 (.pad(CAM_D0), .p2c(cam_a[0]));
    sg13g2_IOPadIn             pad_CAM_D1 (.pad(CAM_D1), .p2c(cam_a[1]));
    sg13g2_IOPadIn             pad_CAM_D2 (.pad(CAM_D2), .p2c(cam_a[2]));
    sg13g2_IOPadIn             pad_CAM_D3 (.pad(CAM_D3), .p2c(cam_a[3]));
    sg13g2_IOPadIn             pad_CAM_D4 (.pad(CAM_D4), .p2c(cam_a[4]));
    sg13g2_IOPadIn             pad_CAM_D5 (.pad(CAM_D5), .p2c(cam_a[5]));
    sg13g2_IOPadIn             pad_CAM_D6 (.pad(CAM_D6), .p2c(cam_a[6]));
    sg13g2_IOPadIn             pad_CAM_D7 (.pad(CAM_D7), .p2c(cam_a[7]));
    sg13g2_IOPadOut16mA        pad_CAM_XCLK (.pad(CAM_XCLK), .c2p(cam_xclk));
    sg13g2_IOPadOut4mA         pad_CAM_RST_N (.pad(CAM_RST_N), .c2p(slow_o[5]));
    sg13g2_IOPadOut4mA         pad_CAM_PWR_EN (.pad(CAM_PWR_EN), .c2p(slow_o[4]));
    sg13g2_IOPadInOut4mA       pad_CAM_SCL (.pad(CAM_SCL), .c2p(gpio_out[21]), .c2p_en(gpio_oe[21]), .p2c(gpio_in[21]));
    sg13g2_IOPadInOut4mA       pad_CAM_SDA (.pad(CAM_SDA), .c2p(gpio_out[22]), .c2p_en(gpio_oe[22]), .p2c(gpio_in[22]));
    sg13g2_IOPadOut16mA        pad_DISP_SCK (.pad(DISP_SCK), .c2p(disp_sck));
    sg13g2_IOPadOut4mA         pad_DISP_CS_N (.pad(DISP_CS_N), .c2p(disp_cs_n));
    sg13g2_IOPadInOut16mA      pad_DISP_D0 (.pad(DISP_D0), .c2p(disp_d_o[0]), .c2p_en(disp_d_oe[0]), .p2c(disp_d_i[0]));
    sg13g2_IOPadInOut16mA      pad_DISP_D1 (.pad(DISP_D1), .c2p(disp_d_o[1]), .c2p_en(disp_d_oe[1]), .p2c(disp_d_i[1]));
    sg13g2_IOPadInOut16mA      pad_DISP_D2 (.pad(DISP_D2), .c2p(disp_d_o[2]), .c2p_en(disp_d_oe[2]), .p2c(disp_d_i[2]));
    sg13g2_IOPadInOut16mA      pad_DISP_D3 (.pad(DISP_D3), .c2p(disp_d_o[3]), .c2p_en(disp_d_oe[3]), .p2c(disp_d_i[3]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D4 (.pad(DISP_D4), .c2p(disp_d_o[4]), .c2p_en(disp_d_oe[4]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D5 (.pad(DISP_D5), .c2p(disp_d_o[5]), .c2p_en(disp_d_oe[5]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D6 (.pad(DISP_D6), .c2p(disp_d_o[6]), .c2p_en(disp_d_oe[6]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D7 (.pad(DISP_D7), .c2p(disp_d_o[7]), .c2p_en(disp_d_oe[7]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D8 (.pad(DISP_D8), .c2p(disp_d_o[8]), .c2p_en(disp_d_oe[8]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D9 (.pad(DISP_D9), .c2p(disp_d_o[9]), .c2p_en(disp_d_oe[9]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D10 (.pad(DISP_D10), .c2p(disp_d_o[10]), .c2p_en(disp_d_oe[10]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D11 (.pad(DISP_D11), .c2p(disp_d_o[11]), .c2p_en(disp_d_oe[11]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D12 (.pad(DISP_D12), .c2p(disp_d_o[12]), .c2p_en(disp_d_oe[12]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D13 (.pad(DISP_D13), .c2p(disp_d_o[13]), .c2p_en(disp_d_oe[13]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D14 (.pad(DISP_D14), .c2p(disp_d_o[14]), .c2p_en(disp_d_oe[14]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D15 (.pad(DISP_D15), .c2p(disp_d_o[15]), .c2p_en(disp_d_oe[15]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D16 (.pad(DISP_D16), .c2p(disp_d_o[16]), .c2p_en(disp_d_oe[16]));
    sg13g2_IOPadTriOut16mA     pad_DISP_D17 (.pad(DISP_D17), .c2p(disp_d_o[17]), .c2p_en(disp_d_oe[17]));
    sg13g2_IOPadOut4mA         pad_DISP_RST_N (.pad(DISP_RST_N), .c2p(slow_o[6]));
    sg13g2_IOPadIn             pad_DISP_TE (.pad(DISP_TE), .p2c(gpio_in[20]));
    sg13g2_IOPadOut4mA         pad_MIC_CLK (.pad(MIC_CLK), .c2p(pdm_clk));
    sg13g2_IOPadIn             pad_MIC_DAT (.pad(MIC_DAT), .p2c(pdm_dat));

    // VDDIO_SYS
    sg13g2_IOPadIn             pad_CLK48 (.pad(CLK48), .p2c(clk_pin));
    sg13g2_IOPadIn             pad_RST_N (.pad(RST_N), .p2c(rst_pin));
    sg13g2_IOPadOut4mA         pad_POWER_OFF (.pad(POWER_OFF), .c2p(poweroff));
    sg13g2_IOPadIn             pad_BOOT0 (.pad(BOOT0), .p2c(gpio_in[0]));
    sg13g2_IOPadIn             pad_BOOT1 (.pad(BOOT1), .p2c(gpio_in[1]));
    sg13g2_IOPadIn             pad_KEY_POWER_N (.pad(KEY_POWER_N), .p2c(gpio_in[2]));
    sg13g2_IOPadIn             pad_KEY_VOL_UP_N (.pad(KEY_VOL_UP_N), .p2c(gpio_in[3]));
    sg13g2_IOPadIn             pad_KEY_VOL_DOWN_N (.pad(KEY_VOL_DOWN_N), .p2c(gpio_in[4]));
    sg13g2_IOPadIn             pad_KEY_HOME_N (.pad(KEY_HOME_N), .p2c(gpio_in[5]));
    sg13g2_IOPadIn             pad_KEY_BACK_N (.pad(KEY_BACK_N), .p2c(gpio_in[6]));
    sg13g2_IOPadIn             pad_KEY_ENTER_N (.pad(KEY_ENTER_N), .p2c(gpio_in[7]));
    sg13g2_IOPadOut16mA        pad_SD_SCK (.pad(SD_SCK), .c2p(sd_sck));
    sg13g2_IOPadOut4mA         pad_SD_MOSI (.pad(SD_MOSI), .c2p(sd_mosi));
    sg13g2_IOPadIn             pad_SD_MISO (.pad(SD_MISO), .p2c(sd_miso));
    sg13g2_IOPadOut4mA         pad_SD_CS_N (.pad(SD_CS_N), .c2p(sd_cs_n));
    sg13g2_IOPadOut16mA        pad_SPI_SCK (.pad(SPI_SCK), .c2p(spi_sck));
    sg13g2_IOPadOut4mA         pad_SPI_MOSI (.pad(SPI_MOSI), .c2p(spi_mosi));
    sg13g2_IOPadIn             pad_SPI_MISO (.pad(SPI_MISO), .p2c(spi_miso));
    sg13g2_IOPadOut4mA         pad_SPI_CS_N (.pad(SPI_CS_N), .c2p(spi_cs_n));
    sg13g2_IOPadOut4mA         pad_CON_TX (.pad(CON_TX), .c2p(slow_o[7]));
    sg13g2_IOPadIn             pad_CON_RX (.pad(CON_RX), .p2c(con_rxd));
    sg13g2_IOPadIn             pad_JTAG_TCK (.pad(JTAG_TCK), .p2c(jtag_tck));
    sg13g2_IOPadIn             pad_JTAG_TMS (.pad(JTAG_TMS), .p2c(jtag_tms));
    sg13g2_IOPadIn             pad_JTAG_TDI (.pad(JTAG_TDI), .p2c(jtag_tdi));
    sg13g2_IOPadTriOut16mA     pad_JTAG_TDO (.pad(JTAG_TDO), .c2p(jtag_tdo), .c2p_en(jtag_tdo_oe));
    sg13g2_IOPadIn             pad_JTAG_TRST_N (.pad(JTAG_TRST_N), .p2c(jtag_trst_n));
    sg13g2_IOPadOut16mA        pad_SPK_BCLK (.pad(SPK_BCLK), .c2p(i2s_bclk));
    sg13g2_IOPadOut4mA         pad_SPK_LRCLK (.pad(SPK_LRCLK), .c2p(i2s_lrclk));
    sg13g2_IOPadOut4mA         pad_SPK_DAT (.pad(SPK_DAT), .c2p(i2s_sdo));
    sg13g2_IOPadOut4mA         pad_SPK_EN (.pad(SPK_EN), .c2p(slow_o[3]));
    sg13g2_IOPadInOut4mA       pad_I2C_SCL (.pad(I2C_SCL), .c2p(gpio_out[23]), .c2p_en(gpio_oe[23]), .p2c(gpio_in[23]));
    sg13g2_IOPadInOut4mA       pad_I2C_SDA (.pad(I2C_SDA), .c2p(gpio_out[24]), .c2p_en(gpio_oe[24]), .p2c(gpio_in[24]));
    sg13g2_IOPadIn             pad_TOUCH_INT (.pad(TOUCH_INT), .p2c(gpio_in[8]));
    sg13g2_IOPadIn             pad_GYRO_INT (.pad(GYRO_INT), .p2c(gpio_in[9]));
    sg13g2_IOPadIn             pad_POWER_INT (.pad(POWER_INT), .p2c(gpio_in[10]));
    sg13g2_IOPadInOut4mA       pad_GPIO25 (.pad(GPIO25), .c2p(gpio_out[25]), .c2p_en(gpio_oe[25]), .p2c(gpio_in[25]));
    sg13g2_IOPadInOut4mA       pad_GPIO26 (.pad(GPIO26), .c2p(gpio_out[26]), .c2p_en(gpio_oe[26]), .p2c(gpio_in[26]));
    sg13g2_IOPadInOut4mA       pad_GPIO27 (.pad(GPIO27), .c2p(gpio_out[27]), .c2p_en(gpio_oe[27]), .p2c(gpio_in[27]));
    sg13g2_IOPadInOut4mA       pad_GPIO28 (.pad(GPIO28), .c2p(gpio_out[28]), .c2p_en(gpio_oe[28]), .p2c(gpio_in[28]));
    sg13g2_IOPadInOut4mA       pad_GPIO29 (.pad(GPIO29), .c2p(gpio_out[29]), .c2p_en(gpio_oe[29]), .p2c(gpio_in[29]));
    sg13g2_IOPadInOut4mA       pad_GPIO30 (.pad(GPIO30), .c2p(gpio_out[30]), .c2p_en(gpio_oe[30]), .p2c(gpio_in[30]));

    // ------------------------------------------------------------ supplies
    // The ring is cut into seven parts, because its pads run at different voltages. Each part
    // has its own pad supply and ground, and pads for the core supply. They have no logic pins.
    (* keep *) sg13g2_IOPadIOVdd pwr_FRONT_IOVdd0 (), pwr_FRONT_IOVdd1 (), pwr_FRONT_IOVdd2 ();
    (* keep *) sg13g2_IOPadIOVss pwr_FRONT_IOVss0 (), pwr_FRONT_IOVss1 (), pwr_FRONT_IOVss2 ();
    (* keep *) sg13g2_IOPadVdd pwr_FRONT_Vdd0 (), pwr_FRONT_Vdd1 ();
    (* keep *) sg13g2_IOPadVss pwr_FRONT_Vss0 (), pwr_FRONT_Vss1 ();
    (* keep *) sg13g2_IOPadIOVdd pwr_MEM_IOVdd0 (), pwr_MEM_IOVdd1 (), pwr_MEM_IOVdd2 (), pwr_MEM_IOVdd3 ();
    (* keep *) sg13g2_IOPadIOVss pwr_MEM_IOVss0 (), pwr_MEM_IOVss1 (), pwr_MEM_IOVss2 (), pwr_MEM_IOVss3 ();
    (* keep *) sg13g2_IOPadVdd pwr_MEM_Vdd0 ();
    (* keep *) sg13g2_IOPadVss pwr_MEM_Vss0 ();
    (* keep *) sg13g2_IOPadIOVdd pwr_EMMC_IOVdd0 (), pwr_EMMC_IOVdd1 ();
    (* keep *) sg13g2_IOPadIOVss pwr_EMMC_IOVss0 (), pwr_EMMC_IOVss1 ();
    (* keep *) sg13g2_IOPadVdd pwr_EMMC_Vdd0 ();
    (* keep *) sg13g2_IOPadVss pwr_EMMC_Vss0 ();
    (* keep *) sg13g2_IOPadIOVdd pwr_SYSN_IOVdd0 (), pwr_SYSN_IOVdd1 ();
    (* keep *) sg13g2_IOPadIOVss pwr_SYSN_IOVss0 (), pwr_SYSN_IOVss1 ();
    (* keep *) sg13g2_IOPadVdd pwr_SYSN_Vdd0 (), pwr_SYSN_Vdd1 ();
    (* keep *) sg13g2_IOPadVss pwr_SYSN_Vss0 (), pwr_SYSN_Vss1 ();
    (* keep *) sg13g2_IOPadIOVdd pwr_SYSS_IOVdd0 (), pwr_SYSS_IOVdd1 ();
    (* keep *) sg13g2_IOPadIOVss pwr_SYSS_IOVss0 (), pwr_SYSS_IOVss1 ();
    (* keep *) sg13g2_IOPadVdd pwr_SYSS_Vdd0 ();
    (* keep *) sg13g2_IOPadVss pwr_SYSS_Vss0 ();
    (* keep *) sg13g2_IOPadIOVdd pwr_USB_IOVdd0 ();
    (* keep *) sg13g2_IOPadIOVss pwr_USB_IOVss0 ();
    (* keep *) sg13g2_IOPadVdd pwr_USB_Vdd0 ();
    (* keep *) sg13g2_IOPadVss pwr_USB_Vss0 ();
    (* keep *) sg13g2_IOPadIOVdd pwr_MODEM_IOVdd0 ();
    (* keep *) sg13g2_IOPadIOVss pwr_MODEM_IOVss0 ();
    (* keep *) sg13g2_IOPadVdd pwr_MODEM_Vdd0 ();
    (* keep *) sg13g2_IOPadVss pwr_MODEM_Vss0 ();

    // ------------------------------------------------------------ clock and reset
    // The reset starts at once and ends 65,536 clocks after the pin. It also starts when the
    // supply comes up without the pin's help. In scan mode the pin resets the chip directly.
    wire        clk = clk_pin;
    wire        rst_own_n, alive, test_hold, scan_mode;
    g1r1_reset u_reset (.clk, .pin_n(rst_pin), .hold(test_hold), .rst_n(rst_own_n), .alive);
    wire        rst_n = scan_mode ? rst_pin : rst_own_n;

    // ------------------------------------------------------------ test after manufacture
    // The controller and the scan chains' ends reach the rest through these buffers, which
    // layout/scan.tcl connects: test_out/test_in pairs, and one test_in for each memory's result.
    localparam int NMEM = 41;
    wire             tdo_dbg, tdo_oe_dbg, tdo_test, tdo_mine;
    wire [15:0]      test_bus;
    wire [NMEM-1:0]  test_fail;
    wire [7:0]       scan_out;
    g1r1_test_in  #(NMEM) u_res   (.t(test_fail));
    g1r1_test_in  #(8)    u_sout  (.t(scan_out));
    g1r1_test_out #(16)   u_bus   (.t(test_bus));
    g1r1_test_out #(8)    u_sin   (.t(cam_a[7:0]));
    g1r1_test_out #(1)    u_shift (.t(scan_mode && cam_a[9]));
    g1r1_selftest #(.NMEM(NMEM)) u_test (
        .clk, .alive, .tck(jtag_tck), .tms(jtag_tms), .tdi(jtag_tdi), .trst_n(jtag_trst_n), .tdo(tdo_test), .tdo_mine,
        .hold(test_hold), .scan_mode, .test(test_bus), .fail(test_fail));
    assign jtag_tdo    = tdo_mine ? tdo_test : tdo_dbg;
    assign jtag_tdo_oe = tdo_oe_dbg;
    // the chains' outputs share eight slow pins
    wire [7:0] slow   = {con_txd, gpio_out[19], gpio_out[18], gpio_out[17], gpio_out[16], gpio_out[15], gpio_out[14], gpio_out[13]};
    assign     slow_o = scan_mode ? scan_out : slow;

    // The camera's signals follow its own clock
    logic [10:0] cam_m, cam_s;
    always_ff @(posedge clk) begin cam_m <= cam_a; cam_s <= cam_m; end

    // ------------------------------------------------------------ serial lines
    wire        ctv, ctr, crv, mtv, mtr, mrv;
    wire [7:0]  ctd, crd, mtd, mrd;
    wire [15:0] cdiv, mdiv;
    g1r1_uart_line u_con   (.clk, .rst_n, .divisor(cdiv), .tx_valid(ctv), .tx_data(ctd), .tx_ready(ctr), .rx_valid(crv), .rx_data(crd), .txd(con_txd), .rxd(con_rxd));
    g1r1_uart_line u_modem (.clk, .rst_n, .divisor(mdiv), .tx_valid(mtv), .tx_data(mtd), .tx_ready(mtr), .rx_valid(mrv), .rx_data(mrd), .txd(modem_txd), .rxd(modem_rxd));

`ifndef AURORA_SIM_PADS
    wire ram_phase = 1'b0;
`endif
    // ------------------------------------------------------------ the design
    aurora_g1r1_soc #(.BOOTROM_FILE(BOOTROM_FILE)) u_soc (
        .clk, .rst_n,
        .ram_phase, .ram_rst_n, .ram_cs_n, .ram_ck, .ram_ck_n, .ram_dq_o, .ram_dq_oe, .ram_dq_i, .ram_rwds_o, .ram_rwds_oe, .ram_rwds_i,
        .mem_req(), .mem_addr(), .mem_we(), .mem_be(), .mem_wdata(), .mem_gnt(1'b0), .mem_rvalid(1'b0), .mem_rdata(64'd0),
        .uart_tx_valid(ctv), .uart_tx_data(ctd), .uart_tx_ready(ctr), .uart_rx_valid(crv), .uart_rx_data(crd), .uart_divisor(cdiv),
        .modem_tx_valid(mtv), .modem_tx_data(mtd), .modem_tx_ready(mtr), .modem_rx_valid(mrv), .modem_rx_data(mrd), .modem_divisor(mdiv),
        .modem_cts_n, .modem_rts_n,
        .sd_sck, .sd_mosi, .sd_miso, .sd_cs_n, .spi_sck, .spi_mosi, .spi_miso, .spi_cs_n,
        .emmc_clk, .emmc_rst_n, .emmc_cmd_i, .emmc_cmd_o, .emmc_cmd_oe, .emmc_dat_i, .emmc_dat_o, .emmc_dat_oe,
        .disp_sck, .disp_cs_n, .disp_d_o, .disp_d_oe, .disp_d_i,
        .cam_xclk, .cam_pclk(cam_s[10]), .cam_vsync(cam_s[9]), .cam_href(cam_s[8]), .cam_data(cam_s[7:0]),
        .i2s_bclk, .i2s_lrclk, .i2s_sdo, .pdm_clk, .pdm_dat,
        .usb_clk(clk), .usb_dp_i, .usb_dp_o, .usb_dp_oe, .usb_dm_i, .usb_dm_o, .usb_dm_oe,
        .jtag_tck, .jtag_tms, .jtag_tdi, .jtag_trst_n(jtag_trst_n && alive), .jtag_tdo(tdo_dbg), .jtag_tdo_oe(tdo_oe_dbg), .scan_mode,
        .poweroff, .reboot(), .sys_code(), .gpio_out, .gpio_oe, .gpio_in);
endmodule

`default_nettype wire
