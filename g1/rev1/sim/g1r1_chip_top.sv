// Simulation top with the whole chip, pads included, in place of the design alone. It has the
// same ports as sim/g1r1_sim_top.sv, so the same test bench runs it (make chip-test).
`default_nettype none
module g1r1_sim_top (
    input  wire         clk,
    input  wire         rst_n,
    output wire         uart_tx_valid,  output wire [7:0]  uart_tx_data,
    input  wire         uart_rx_valid,  input  wire [7:0]  uart_rx_data,
    output wire         modem_tx_valid, output wire [7:0]  modem_tx_data,
    input  wire         modem_rx_valid, input  wire [7:0]  modem_rx_data,
    input  wire         modem_cts_n, output wire modem_rts_n,
    output wire         sd_sck, output wire sd_mosi, input wire sd_miso, output wire sd_cs_n,
    output wire         spi_sck, output wire spi_mosi, input wire spi_miso, output wire spi_cs_n,
    output wire         disp_sck, output wire disp_cs_n, output wire [17:0] disp_d_o, output wire [17:0] disp_d_oe, input wire [3:0] disp_d_i,
    output wire         cam_xclk,
    input  wire         cam_pclk, input wire cam_vsync, input wire cam_href, input wire [7:0] cam_data,
    input  wire         usb_clk, input wire usb_dp_i, input wire usb_dm_i,
    output wire         usb_dp_o, output wire usb_dm_o, output wire usb_oe,
    output wire         emmc_clk, output wire emmc_rst_n, input wire emmc_cmd_i, output wire emmc_cmd_o, output wire emmc_cmd_oe,
    input  wire  [7:0]  emmc_dat_i, output wire [7:0] emmc_dat_o, output wire emmc_dat_oe,
    input  wire         ram_phase, output wire ram_rst_n, output wire [1:0] ram_cs_n, output wire ram_ck,
    output wire  [7:0]  ram_dq_o, output wire ram_dq_oe, input wire [7:0] ram_dq_i,
    output wire         ram_rwds_o, output wire ram_rwds_oe, input wire ram_rwds_i,
    input  wire         jtag_tck, input wire jtag_tms, input wire jtag_tdi, input wire jtag_trst_n, output wire jtag_tdo,
    output wire         poweroff, output wire reboot, output wire [15:0] sys_code,
    output wire  [31:0] gpio_out, output wire [31:0] gpio_oe, input wire [31:0] gpio_in
);
    // the lines between chip and board: whoever drives, or the board's pull-up
    tri1 [7:0]  dq, emmc_d;
    tri1        rwds, emmc_c, dp, dm, scl0, sda0, scl1, sda1;
    tri1 [17:0] disp_d;
    tri1 [30:25] io;
    wire        con_tx, con_rx, mod_tx, mod_rx;
    assign ram_dq_o   = dq;      assign ram_dq_oe   = u_chip.ram_dq_oe;   assign dq   = ram_dq_oe ? 'z : ram_dq_i;
    assign ram_rwds_o = rwds;    assign ram_rwds_oe = u_chip.ram_rwds_oe; assign rwds = ram_rwds_oe ? 'z : ram_rwds_i;
    assign emmc_dat_o = emmc_d;  assign emmc_dat_oe = u_chip.emmc_dat_oe; assign emmc_d = emmc_dat_oe ? 'z : emmc_dat_i;
    assign emmc_cmd_o = emmc_c;  assign emmc_cmd_oe = u_chip.emmc_cmd_oe; assign emmc_c = emmc_cmd_oe ? 'z : emmc_cmd_i;
    assign usb_dp_o = dp; assign usb_dm_o = dm; assign usb_oe = u_chip.usb_dp_oe;
    assign dp = usb_oe ? 'z : usb_dp_i; assign dm = usb_oe ? 'z : usb_dm_i;
    assign disp_d_o = disp_d; assign disp_d_oe = u_chip.disp_d_oe;
    for (genvar i = 0; i < 4; i++) begin : g_disp assign disp_d[i] = disp_d_oe[i] ? 1'bz : disp_d_i[i]; end
    // GPIO: what the chip drives, and what the board does
    assign gpio_oe = u_chip.gpio_oe;
    assign scl0 = gpio_oe[21] ? 1'bz : gpio_in[21]; assign sda0 = gpio_oe[22] ? 1'bz : gpio_in[22];
    assign scl1 = gpio_oe[23] ? 1'bz : gpio_in[23]; assign sda1 = gpio_oe[24] ? 1'bz : gpio_in[24];
    for (genvar i = 25; i < 31; i++) begin : g_io assign io[i] = gpio_oe[i] ? 1'bz : gpio_in[i]; end
    wire [19:13] po;
    assign gpio_out = {1'b0, io, sda1, scl1, sda0, scl0, 1'b0, po, 13'd0};
    assign reboot = 1'b0; // no pins for these
`ifdef GATES
    assign sys_code = 16'h5555;               // the gates have no such name: the console tells the result
`else
    assign sys_code = u_chip.u_soc.sys_code;
`endif

    // the other ends of the two serial lines, at 115200 baud from 48 MHz
    localparam logic [15:0] Div = 16'd26;
    wire con_busy_n, mod_busy_n;
    logic       cp, mp; logic [7:0] cb, mb;                            // a byte waiting for its line
    always_ff @(posedge clk) begin
        if (uart_rx_valid) begin cp <= 1'b1; cb <= uart_rx_data; end else if (con_busy_n) cp <= 1'b0;
        if (modem_rx_valid) begin mp <= 1'b1; mb <= modem_rx_data; end else if (mod_busy_n) mp <= 1'b0;
        if (!rst_n) {cp, mp} <= '0;
    end
    g1r1_uart_line u_term (.clk, .rst_n, .divisor(Div), .tx_valid(cp), .tx_data(cb), .tx_ready(con_busy_n), .rx_valid(uart_tx_valid), .rx_data(uart_tx_data), .txd(con_rx), .rxd(con_tx));
    g1r1_uart_line u_mod  (.clk, .rst_n, .divisor(Div), .tx_valid(mp), .tx_data(mb), .tx_ready(mod_busy_n), .rx_valid(modem_tx_valid), .rx_data(modem_tx_data), .txd(mod_rx), .rxd(mod_tx));

    g1r1_chip u_chip (
        .ram_phase, .CLK48(clk), .RST_N(rst_n), .POWER_OFF(poweroff),
        .MEM_DQ0(dq[0]), .MEM_DQ1(dq[1]), .MEM_DQ2(dq[2]), .MEM_DQ3(dq[3]), .MEM_DQ4(dq[4]), .MEM_DQ5(dq[5]), .MEM_DQ6(dq[6]), .MEM_DQ7(dq[7]),
        .MEM_DQ0_B(), .MEM_DQ1_B(), .MEM_DQ2_B(), .MEM_DQ3_B(), .MEM_DQ4_B(), .MEM_DQ5_B(), .MEM_DQ6_B(), .MEM_DQ7_B(),
        .MEM_RWDS(rwds), .MEM_RWDS_B(), .MEM_CK(ram_ck), .MEM_CK_B(), .MEM_CK_N(), .MEM_CK_N_B(),
        .MEM_CS0_N(ram_cs_n[0]), .MEM_CS1_N(ram_cs_n[1]), .MEM_RST_N(ram_rst_n),
        .EMMC_CLK(emmc_clk), .EMMC_CMD(emmc_c), .EMMC_RST_N(emmc_rst_n),
        .EMMC_D0(emmc_d[0]), .EMMC_D1(emmc_d[1]), .EMMC_D2(emmc_d[2]), .EMMC_D3(emmc_d[3]), .EMMC_D4(emmc_d[4]), .EMMC_D5(emmc_d[5]), .EMMC_D6(emmc_d[6]), .EMMC_D7(emmc_d[7]),
        .MODEM_TX(mod_tx), .MODEM_RX(mod_rx), .MODEM_RTS_N(modem_rts_n), .MODEM_CTS_N(modem_cts_n), .MODEM_DTR_N(po[13]), .MODEM_RI_N(gpio_in[12]),
        .MODEM_STATUS(gpio_in[11]), .MODEM_PWRKEY(po[14]), .MODEM_RESET(po[15]), .USB_DP(dp), .USB_DM(dm),
        .CAM_PCLK(cam_pclk), .CAM_VSYNC(cam_vsync), .CAM_HREF(cam_href), .CAM_D0(cam_data[0]), .CAM_D1(cam_data[1]), .CAM_D2(cam_data[2]), .CAM_D3(cam_data[3]),
        .CAM_D4(cam_data[4]), .CAM_D5(cam_data[5]), .CAM_D6(cam_data[6]), .CAM_D7(cam_data[7]), .CAM_XCLK(cam_xclk), .CAM_RST_N(po[18]), .CAM_PWR_EN(po[17]),
        .CAM_SCL(scl0), .CAM_SDA(sda0), .DISP_SCK(disp_sck), .DISP_CS_N(disp_cs_n), .DISP_D0(disp_d[0]), .DISP_D1(disp_d[1]), .DISP_D2(disp_d[2]), .DISP_D3(disp_d[3]),
        .DISP_D4(disp_d[4]), .DISP_D5(disp_d[5]), .DISP_D6(disp_d[6]), .DISP_D7(disp_d[7]), .DISP_D8(disp_d[8]), .DISP_D9(disp_d[9]), .DISP_D10(disp_d[10]), .DISP_D11(disp_d[11]), .DISP_D12(disp_d[12]), .DISP_D13(disp_d[13]), .DISP_D14(disp_d[14]), .DISP_D15(disp_d[15]), .DISP_D16(disp_d[16]), .DISP_D17(disp_d[17]),
        .DISP_RST_N(po[19]), .DISP_TE(gpio_in[20]), .MIC_CLK(), .MIC_DAT(1'b0),
        .BOOT0(gpio_in[0]), .BOOT1(gpio_in[1]), .KEY_POWER_N(gpio_in[2]), .KEY_VOL_UP_N(gpio_in[3]), .KEY_VOL_DOWN_N(gpio_in[4]),
        .KEY_HOME_N(gpio_in[5]), .KEY_BACK_N(gpio_in[6]), .KEY_ENTER_N(gpio_in[7]), .SD_SCK(sd_sck), .SD_MOSI(sd_mosi), .SD_MISO(sd_miso), .SD_CS_N(sd_cs_n),
        .SPI_SCK(spi_sck), .SPI_MOSI(spi_mosi), .SPI_MISO(spi_miso), .SPI_CS_N(spi_cs_n),
        .CON_TX(con_tx), .CON_RX(con_rx), .JTAG_TCK(jtag_tck), .JTAG_TMS(jtag_tms), .JTAG_TDI(jtag_tdi), .JTAG_TDO(jtag_tdo), .JTAG_TRST_N(jtag_trst_n),
        .SPK_BCLK(), .SPK_LRCLK(), .SPK_DAT(), .SPK_EN(po[16]), .I2C_SCL(scl1), .I2C_SDA(sda1), .TOUCH_INT(gpio_in[8]), .GYRO_INT(gpio_in[9]), .POWER_INT(gpio_in[10]),
        .GPIO25(io[25]), .GPIO26(io[26]), .GPIO27(io[27]), .GPIO28(io[28]), .GPIO29(io[29]), .GPIO30(io[30]));
    wire unused = &{1'b0, usb_clk};
endmodule
`default_nettype wire
