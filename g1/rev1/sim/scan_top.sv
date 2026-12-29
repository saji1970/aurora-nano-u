// The chip in a tester: only the pins of the two tests after manufacture are used, all other
// inputs stand still (low, or high if their name ends in _N). For sim/scan_tb.cpp.
`default_nettype none
module scan_top (
    input wire clk, input wire rst_n, input wire tck, input wire tms, input wire tdi, input wire trst_n, output wire tdo,
    input wire shift, input wire [7:0] si, output wire [7:0] so
);
    g1r1_chip u_chip (
        .ram_phase(1'b0),
        .MEM_DQ0(), .MEM_DQ0_B(), .MEM_DQ1(), .MEM_DQ1_B(), .MEM_DQ2(), .MEM_DQ2_B(),
        .MEM_DQ3(), .MEM_DQ3_B(), .MEM_DQ4(), .MEM_DQ4_B(), .MEM_DQ5(), .MEM_DQ5_B(),
        .MEM_DQ6(), .MEM_DQ6_B(), .MEM_DQ7(), .MEM_DQ7_B(), .MEM_RWDS(), .MEM_RWDS_B(),
        .MEM_CK(), .MEM_CK_B(), .MEM_CK_N(), .MEM_CK_N_B(), .MEM_CS0_N(), .MEM_CS1_N(),
        .MEM_RST_N(), .EMMC_CLK(), .EMMC_CMD(), .EMMC_D0(), .EMMC_D1(), .EMMC_D2(),
        .EMMC_D3(), .EMMC_D4(), .EMMC_D5(), .EMMC_D6(), .EMMC_D7(), .EMMC_RST_N(),
        .MODEM_TX(), .MODEM_RX(1'b0), .MODEM_RTS_N(), .MODEM_CTS_N(1'b1), .MODEM_DTR_N(so[0]), .MODEM_RI_N(1'b1),
        .MODEM_STATUS(1'b0), .MODEM_PWRKEY(so[1]), .MODEM_RESET(so[2]), .USB_DP(), .USB_DM(), .CAM_PCLK(1'b0),
        .CAM_VSYNC(shift), .CAM_HREF(1'b0), .CAM_D0(si[0]), .CAM_D1(si[1]), .CAM_D2(si[2]), .CAM_D3(si[3]),
        .CAM_D4(si[4]), .CAM_D5(si[5]), .CAM_D6(si[6]), .CAM_D7(si[7]), .CAM_XCLK(), .CAM_RST_N(so[5]),
        .CAM_PWR_EN(so[4]), .CAM_SCL(), .CAM_SDA(), .DISP_SCK(), .DISP_CS_N(), .DISP_D0(),
        .DISP_D1(), .DISP_D2(), .DISP_D3(), .DISP_RST_N(so[6]), .DISP_TE(1'b0), .MIC_CLK(),
        .MIC_DAT(1'b0), .CLK48(clk), .RST_N(rst_n), .POWER_OFF(), .BOOT0(1'b0), .BOOT1(1'b0),
        .KEY_POWER_N(1'b1), .KEY_VOL_UP_N(1'b1), .KEY_VOL_DOWN_N(1'b1), .KEY_HOME_N(1'b1), .KEY_BACK_N(1'b1), .KEY_ENTER_N(1'b1),
        .SD_SCK(), .SD_MOSI(), .SD_MISO(1'b0), .SD_CS_N(), .CON_TX(so[7]), .CON_RX(1'b0),
        .JTAG_TCK(tck), .JTAG_TMS(tms), .JTAG_TDI(tdi), .JTAG_TDO(tdo), .JTAG_TRST_N(trst_n), .SPK_BCLK(),
        .SPK_LRCLK(), .SPK_DAT(), .SPK_EN(so[3]), .I2C_SCL(), .I2C_SDA(), .TOUCH_INT(1'b0),
        .GYRO_INT(1'b0), .POWER_INT(1'b0), .GPIO25(), .GPIO26(), .GPIO27(), .GPIO28(),
        .GPIO29(), .GPIO30());
endmodule
`default_nettype wire
