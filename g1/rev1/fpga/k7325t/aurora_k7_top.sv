// Aurora G1 rev 1 on the OpenSourceSDRLab Kintex-7 325T board: the whole chip, its memory replaced
// by the board's 1 GB of DDR3 behind LiteDRAM, its picture on HDMI, its storage on the SD card.
// Pins: pins.xdc. What is connected where: README.md.
`default_nettype none

module aurora_k7_top #(parameter int CHIP_MHZ = 31) (   // software.sh must be run with the same number
    input  wire         clk50,
    input  wire  [4:0]  btn_n,                // 0 reset, 1 volume up, 2 volume down, 3 home, 4 enter
    output wire  [7:0]  led,
    input  wire         serial_rx,
    output wire         serial_tx,
    output wire         sd_clk, output wire sd_mosi, output wire sd_cs_n, input wire sd_miso,
    output wire         hdmi_clk_p, output wire hdmi_clk_n,
    output wire  [2:0]  hdmi_d_p, output wire [2:0] hdmi_d_n,
    // header J1
    output wire         cam_xclk, input wire cam_pclk, input wire cam_vsync, input wire cam_href, input wire [7:0] cam_data,
    inout  wire         cam_scl, inout wire cam_sda,
    output wire         modem_tx, input wire modem_rx, output wire modem_rts_n, input wire modem_cts_n,
    inout  wire         usb_dp, inout wire usb_dm,
    output wire         disp_sck, output wire disp_cs_n, inout wire [3:0] disp_d, output wire disp_dir,
    output wire         i2s_bclk, output wire i2s_lrclk, output wire i2s_sdo,
    output wire         mem_uart_tx,          // LiteDRAM's own report while it measures the memory, 115200 baud
    // DDR3
    output wire  [14:0] ddram_a, output wire [2:0] ddram_ba,
    output wire         ddram_ras_n, output wire ddram_cas_n, output wire ddram_we_n, output wire ddram_cs_n,
    output wire  [3:0]  ddram_dm, inout wire [31:0] ddram_dq, inout wire [3:0] ddram_dqs_p, inout wire [3:0] ddram_dqs_n,
    output wire         ddram_clk_p, output wire ddram_clk_n, output wire ddram_cke, output wire ddram_odt, output wire ddram_reset_n
);
    // ------------------------------------------------ clocks
    // The chip runs at CHIP_MHZ, slower than the 48 MHz on the glasses, because that is what the FPGA reaches.
    // 1006.25 MHz / 21 = 47.917 MHz for USB, / 40 = 25.156 MHz pixels, / 8 = 125.8 MHz HDMI bits (both edges).
    // USB is 0.17 % slow, full speed allows 0.25 %.
    wire clk, usb_clk, pclk, bclk, locked, clk50_g;
    k7_clocks u_clocks (.clk50, .clk50_g, .clk, .usb_clk, .pclk, .bclk, .locked);

    // ------------------------------------------------ resets
    wire uclk, urst, init_done, init_error;
    (* ASYNC_REG = "TRUE", keep *) logic [2:0] rb, rd;
    logic [15:0] rcnt;                        // also takes the bounce out of the button
    logic        rst_n, mem_ok;
    always_ff @(posedge clk or negedge locked)
        if (!locked) begin rb <= '0; rd <= '0; rcnt <= '0; rst_n <= 1'b0; mem_ok <= 1'b0; end
        else begin
            rb <= {rb[1:0], btn_n[0]}; rd <= {rd[1:0], init_done};
            mem_ok <= rd[2];
            if (!rb[2] || !mem_ok) rcnt <= '0; else if (!(&rcnt)) rcnt <= rcnt + 16'd1;
            rst_n <= &rcnt;
        end
    // The bridge starts once, when the memory is ready. The button restarts only the chip, and the bridge
    // throws away what the chip had still asked for.
    (* ASYNC_REG = "TRUE", keep *) logic [1:0] ur, pr;
    always_ff @(posedge uclk or posedge urst) if (urst) ur <= '0; else ur <= {ur[0], init_done};
    always_ff @(posedge pclk or negedge locked) if (!locked) pr <= '0; else pr <= {pr[0], 1'b1};

    // ------------------------------------------------ chip
    wire         mreq, mwe, mgnt, mrv; wire [31:0] maddr; wire [7:0] mbe; wire [63:0] mwd, mrd;
    wire         reboot, poweroff; wire [15:0] code;
    wire [31:0]  gpio_out, gpio_oe; wire [31:0] gpio_ext;
    wire         txv, txr, rxv, mtxv, mtxr, mrxv; wire [7:0] txd, rxd, mtxd, mrxd; wire [15:0] div0, div1;
    wire [17:0]  d_o, d_oe; wire sck, csn;
    wire         dpo, dpe, dmo, dme;
    logic [4:0]  b1, b2; always_ff @(posedge clk) begin b1 <= btn_n; b2 <= b1; end
    aurora_g1r1_soc #(.BOOTROM_FILE("build/fpga/sw/bootrom.hex"), .KEY_FILE("build/boot_key.hex"), .TICK_DIV(CHIP_MHZ), .HYPERRAM(0)) u_soc (
        .clk, .rst_n,
        .ram_phase(1'b0), .ram_rst_n(), .ram_cs_n(), .ram_ck(), .ram_ck_n(), .ram_dq_o(), .ram_dq_oe(), .ram_dq_i(8'd0),
        .ram_rwds_o(), .ram_rwds_oe(), .ram_rwds_i(1'b0),
        .mem_req(mreq), .mem_addr(maddr), .mem_we(mwe), .mem_be(mbe), .mem_wdata(mwd), .mem_gnt(mgnt), .mem_rvalid(mrv), .mem_rdata(mrd),
        .uart_tx_valid(txv), .uart_tx_data(txd), .uart_tx_ready(txr), .uart_rx_valid(rxv), .uart_rx_data(rxd), .uart_divisor(div0),
        .modem_tx_valid(mtxv), .modem_tx_data(mtxd), .modem_tx_ready(mtxr), .modem_rx_valid(mrxv), .modem_rx_data(mrxd), .modem_divisor(div1),
        .modem_cts_n, .modem_rts_n,
        .sd_sck(sd_clk), .sd_mosi, .sd_miso, .sd_cs_n,
        .spi_sck(), .spi_mosi(), .spi_miso(1'b1), .spi_cs_n(),
        .emmc_clk(), .emmc_rst_n(), .emmc_cmd_i(1'b1), .emmc_cmd_o(), .emmc_cmd_oe(), .emmc_dat_i(8'hFF), .emmc_dat_o(), .emmc_dat_oe(),
        .disp_sck(sck), .disp_cs_n(csn), .disp_d_o(d_o), .disp_d_oe(d_oe), .disp_d_i(disp_d),
        .cam_xclk, .cam_pclk, .cam_vsync, .cam_href, .cam_data,
        .i2s_bclk, .i2s_lrclk, .i2s_sdo, .pdm_clk(), .pdm_dat(1'b0),
        .usb_clk, .usb_dp_i(usb_dp), .usb_dp_o(dpo), .usb_dp_oe(dpe), .usb_dm_i(usb_dm), .usb_dm_o(dmo), .usb_dm_oe(dme),
        .scan_mode(1'b0), .jtag_tck(1'b0), .jtag_tms(1'b1), .jtag_tdi(1'b1), .jtag_trst_n(1'b0), .jtag_tdo(), .jtag_tdo_oe(),
        .poweroff, .reboot, .sys_code(code), .gpio_out, .gpio_oe,
        .gpio_in((gpio_oe & gpio_out) | (~gpio_oe & gpio_ext)));

    // Boot source 1 = SD card. Buttons as in docs/pins.csv, all other inputs high as with their pull-ups on the glasses board.
    assign gpio_ext = {9'h1FF, cam_sda, cam_scl, 13'h1FFF, b2[4], 1'b1, b2[3], b2[2], b2[1], 1'b1, 2'b01};
    assign cam_scl = gpio_oe[21] && !gpio_out[21] ? 1'b0 : 1'bz;
    assign cam_sda = gpio_oe[22] && !gpio_out[22] ? 1'b0 : 1'bz;
    assign usb_dp = dpe ? dpo : 1'bz;
    assign usb_dm = dme ? dmo : 1'bz;
    wire rgb = d_oe[17];
    assign disp_sck = !rgb && sck; assign disp_cs_n = rgb || csn; assign disp_dir = !rgb && d_oe[4] && d_o[4];
    for (genvar i = 0; i < 4; i++) begin : g_d
        assign disp_d[i] = !rgb && d_oe[i] ? d_o[i] : 1'bz;
    end
    g1r1_uart_line u_line0 (.clk, .rst_n, .divisor(div0), .tx_valid(txv), .tx_data(txd), .tx_ready(txr), .rx_valid(rxv), .rx_data(rxd), .txd(serial_tx), .rxd(serial_rx));
    g1r1_uart_line u_line1 (.clk, .rst_n, .divisor(div1), .tx_valid(mtxv), .tx_data(mtxd), .tx_ready(mtxr), .rx_valid(mrxv), .rx_data(mrxd), .txd(modem_tx), .rxd(modem_rx));
    assign led = {init_error, init_done, rst_n, rgb, gpio_out[16:13]};

    // ------------------------------------------------ memory
    wire cv, cr, cw, wv, wr, rv, rr; wire [24:0] ca; wire [31:0] wm; wire [255:0] wd, rdt;
    g1r1_litedram u_br (.clk, .rst_n(mem_ok), .restart(reboot || !rst_n), .req(mreq && rst_n), .addr(maddr), .we(mwe), .be(mbe), .wdata(mwd), .gnt(mgnt), .rvalid(mrv), .rdata(mrd),
        .uclk, .urst_n(ur[1]), .cmd_valid(cv), .cmd_ready(cr), .cmd_we(cw), .cmd_addr(ca),
        .wdata_valid(wv), .wdata_ready(wr), .wdata_we(wm), .wdata_data(wd), .rdata_valid(rv), .rdata_ready(rr), .rdata_data(rdt));
    litedram_k7 u_dram (
        .clk(clk50_g), .rst(1'b0), .pll_locked(), .init_done, .init_error, .uart_rx(1'b1), .uart_tx(mem_uart_tx), .user_clk(uclk), .user_rst(urst),
        .user_port_soc_cmd_addr(ca), .user_port_soc_cmd_ready(cr), .user_port_soc_cmd_valid(cv), .user_port_soc_cmd_we(cw),
        .user_port_soc_rdata_data(rdt), .user_port_soc_rdata_ready(rr), .user_port_soc_rdata_valid(rv),
        .user_port_soc_wdata_data(wd), .user_port_soc_wdata_ready(wr), .user_port_soc_wdata_valid(wv), .user_port_soc_wdata_we(wm),
        .ddram_a, .ddram_ba, .ddram_ras_n, .ddram_cas_n, .ddram_we_n, .ddram_cs_n, .ddram_dm, .ddram_dq, .ddram_dqs_p, .ddram_dqs_n,
        .ddram_clk_p, .ddram_clk_n, .ddram_cke, .ddram_odt, .ddram_reset_n);

    // ------------------------------------------------ HDMI
    wire [9:0] t [0:3];
    assign t[3] = 10'b0000011111;
    g1r1_hdmi u_hdmi (.clk, .rst_n, .on(rgb), .sck, .de(csn), .vsync(d_o[17]), .rgb(d_o[15:0]),
        .pclk, .prst_n(pr[1]), .tmds_r(t[2]), .tmds_g(t[1]), .tmds_b(t[0]));
    wire [3:0] hp, hn;
    for (genvar i = 0; i < 4; i++) begin : g_tx
        k7_hdmi_out u_o (.pclk, .bclk, .rst(!pr[1]), .d(t[i]), .p(hp[i]), .n(hn[i]));
    end
    assign {hdmi_clk_p, hdmi_d_p} = hp;
    assign {hdmi_clk_n, hdmi_d_n} = hn;
endmodule
`default_nettype wire
