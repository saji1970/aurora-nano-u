# Written by tools/pinmap.py. Pads per side, bottom to top or left to right; {part of the ring} {pads}
set ring_WEST {
    FRONT {pwr_FRONT_IOVdd0 pad_DISP_D17 pad_CAM_D0 pad_CAM_D1 pad_DISP_D16 pad_CAM_D2 pad_CAM_D3 pad_DISP_D15 pad_CAM_D4 pwr_FRONT_IOVss0 pwr_FRONT_Vdd0 pad_CAM_D5 pad_DISP_D14 pad_CAM_D6 pad_CAM_D7 pad_DISP_D13 pad_CAM_HREF pad_CAM_VSYNC pad_DISP_D11 pwr_FRONT_Vss0 pwr_FRONT_IOVdd1 pad_DISP_D12 pad_CAM_PCLK pad_DISP_D10 pad_CAM_XCLK pad_DISP_D9 pad_CAM_SDA pad_CAM_SCL pad_DISP_D8 pwr_FRONT_IOVss1 pwr_FRONT_Vdd1 pad_CAM_RST_N pad_CAM_PWR_EN pad_DISP_D6 pad_DISP_D7 pad_MIC_DAT pad_MIC_CLK pad_DISP_D4 pad_DISP_D5 pwr_FRONT_Vss1 pwr_FRONT_IOVdd2 pad_DISP_TE pad_DISP_RST_N pad_DISP_D3 pad_DISP_D2 pad_DISP_D1 pad_DISP_D0 pad_DISP_CS_N pad_DISP_SCK pwr_FRONT_IOVss2}
}
set ring_EAST {
    EMMC {pwr_EMMC_IOVdd0 pad_EMMC_D7 pad_EMMC_D6 pad_EMMC_D5 pad_EMMC_D4 pwr_EMMC_IOVss0 pwr_EMMC_Vdd0 pad_EMMC_RST_N pad_EMMC_CMD pad_EMMC_CLK pwr_EMMC_Vss0 pwr_EMMC_IOVdd1 pad_EMMC_D3 pad_EMMC_D2 pad_EMMC_D1 pad_EMMC_D0 pwr_EMMC_IOVss1}
    MEM {pwr_MEM_IOVdd0 pad_MEM_DQ7 pad_MEM_DQ7_B pad_MEM_DQ6 pad_MEM_DQ6_B pad_MEM_DQ5 pwr_MEM_IOVss0 pwr_MEM_Vdd0 pad_MEM_DQ5_B pad_MEM_DQ4 pad_MEM_DQ4_B pad_MEM_CS1_N pad_MEM_RWDS pwr_MEM_Vss0 pwr_MEM_IOVdd1 pad_MEM_RWDS_B pad_MEM_CK_N pad_MEM_CK_N_B pad_MEM_CK pad_MEM_CK_B pwr_MEM_IOVss1 pwr_MEM_IOVdd2 pad_MEM_DQ3 pad_MEM_DQ3_B pad_MEM_DQ2 pad_MEM_DQ2_B pad_MEM_DQ1 pwr_MEM_IOVss2 pwr_MEM_IOVdd3 pad_MEM_DQ1_B pad_MEM_DQ0 pad_MEM_DQ0_B pad_MEM_CS0_N pad_MEM_RST_N pwr_MEM_IOVss3}
}
set ring_NORTH {
    SYSN {pwr_SYSN_IOVdd0 pad_KEY_POWER_N pad_KEY_VOL_UP_N pad_KEY_VOL_DOWN_N pad_KEY_HOME_N pad_KEY_BACK_N pad_KEY_ENTER_N pwr_SYSN_IOVss0 pwr_SYSN_Vdd0 pad_BOOT0 pad_BOOT1 pad_CON_TX pad_CON_RX pad_SD_SCK pwr_SYSN_Vss0 pwr_SYSN_IOVdd1 pad_SD_MOSI pad_SD_MISO pad_SD_CS_N pad_JTAG_TCK pad_JTAG_TMS pwr_SYSN_IOVss1 pwr_SYSN_Vdd1 pad_JTAG_TDI pad_JTAG_TDO pad_JTAG_TRST_N pad_POWER_OFF pad_RST_N pad_CLK48 pwr_SYSN_Vss1}
}
set ring_SOUTH {
    SYSS {pwr_SYSS_IOVdd0 pad_SPI_SCK pad_SPI_MISO pad_SPI_CS_N pad_SPI_MOSI pad_I2C_SCL pad_I2C_SDA pwr_SYSS_IOVss0 pwr_SYSS_Vdd0 pad_TOUCH_INT pad_SPK_EN pad_SPK_BCLK pad_SPK_LRCLK pad_SPK_DAT pad_GYRO_INT pad_POWER_INT pwr_SYSS_Vss0 pwr_SYSS_IOVdd1 pad_GPIO25 pad_GPIO26 pad_GPIO27 pad_GPIO28 pad_GPIO29 pad_GPIO30 pwr_SYSS_IOVss1}
    USB {pwr_USB_IOVdd0 pad_USB_DP pwr_USB_IOVss0 pwr_USB_Vdd0 pad_USB_DM pwr_USB_Vss0}
    MODEM {pwr_MODEM_IOVdd0 pad_MODEM_STATUS pad_MODEM_PWRKEY pad_MODEM_RESET pad_MODEM_RI_N pwr_MODEM_IOVss0 pwr_MODEM_Vdd0 pad_MODEM_DTR_N pad_MODEM_CTS_N pad_MODEM_RTS_N pad_MODEM_RX pad_MODEM_TX pwr_MODEM_Vss0}
}
# supply of each part's pads
set ring_supply(FRONT) VDDIO_FRONT
set ring_supply(MEM) VDDIO_MEM
set ring_supply(EMMC) VDDIO_EMMC
set ring_supply(SYSN) VDDIO_SYS
set ring_supply(SYSS) VDDIO_SYS
set ring_supply(USB) VDD_USB
set ring_supply(MODEM) VDDIO_MODEM
