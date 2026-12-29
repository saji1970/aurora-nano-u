// Simulation top: the SoC plus the DRAM model. Everything else outside the
// chip (console, modem, SD card, camera, screen) is modelled in g1r1_tb.cpp.
`default_nettype none
module g1r1_sim_top #(parameter bit HYPERRAM = 1, RGB = 0) (
    input  wire         clk,
    input  wire         rst_n,
    output wire         uart_tx_valid,  output wire [7:0]  uart_tx_data,
    input  wire         uart_rx_valid,  input  wire [7:0]  uart_rx_data,
    output wire         modem_tx_valid, output wire [7:0]  modem_tx_data,
    input  wire         modem_rx_valid, input  wire [7:0]  modem_rx_data,
    input  wire         modem_cts_n, output wire modem_rts_n,
    output wire         sd_sck, output wire sd_mosi, input wire sd_miso, output wire sd_cs_n,
    output wire         disp_sck, output wire disp_cs_n, output wire [3:0] disp_d_o, output wire [3:0] disp_d_oe, input wire [3:0] disp_d_i,
    output wire         pix_valid, output wire pix_de, output wire pix_vsync, output wire [23:0] pix_rgb,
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
    // a pin that is an output reads back its own level
    wire [31:0] gpio_pin = (gpio_oe & gpio_out) | (~gpio_oe & gpio_in);
    wire        mreq, mwe, mgnt, mrv;
    wire [31:0] maddr;
    wire [7:0]  mbe;
    wire [63:0] mwd, mrd;
    wire [15:0] div0, div1;
    wire        mtx;
    assign      modem_tx_valid = mtx && mready;      // one pulse per byte for the C++ model
    wire        hs, bclk, lrclk, sdo, pdmc;

    // The modem line takes one byte per 10 bit times (115200 baud), so the
    // transmit FIFO and its interrupt are exercised as on a real wire.
    logic [12:0] mbaud;
    wire         mready = (mbaud == 13'd0);
    always_ff @(posedge clk)
        if (!rst_n) mbaud <= '0;
        else if (mtx && mready) mbaud <= 13'd4339;
        else if (!mready) mbaud <= mbaud - 13'd1;

    aurora_g1r1_soc #(.BOOTROM_FILE("bootrom.hex"), .TICK_DIV(48), .HYPERRAM(HYPERRAM), .RGB(RGB)) u_soc (
        .clk, .rst_n,
        .ram_phase, .ram_rst_n, .ram_cs_n, .ram_ck, .ram_ck_n(), .ram_dq_o, .ram_dq_oe, .ram_dq_i,
        .ram_rwds_o, .ram_rwds_oe, .ram_rwds_i,
        .mem_req(mreq), .mem_addr(maddr), .mem_we(mwe), .mem_be(mbe), .mem_wdata(mwd),
        .mem_gnt(mgnt), .mem_rvalid(mrv), .mem_rdata(mrd),
        .uart_tx_valid, .uart_tx_data, .uart_tx_ready(1'b1), .uart_rx_valid, .uart_rx_data, .uart_divisor(div0),
        .modem_tx_valid(mtx), .modem_tx_data, .modem_tx_ready(mready), .modem_rx_valid, .modem_rx_data, .modem_divisor(div1), .modem_cts_n, .modem_rts_n,
        .sd_sck, .sd_mosi, .sd_miso, .sd_cs_n,
        .disp_sck, .disp_cs_n, .disp_d_o, .disp_d_oe, .disp_d_i,
        .pix_valid, .pix_de, .pix_hsync(hs), .pix_vsync, .pix_rgb,
        .cam_xclk, .cam_pclk, .cam_vsync, .cam_href, .cam_data,
        .jtag_tck, .jtag_tms, .jtag_tdi, .jtag_trst_n, .jtag_tdo, .jtag_tdo_oe(), .scan_mode(1'b0),
        .i2s_bclk(bclk), .i2s_lrclk(lrclk), .i2s_sdo(sdo), .pdm_clk(pdmc), .pdm_dat(1'b0),
        .usb_clk, .usb_dp_i, .usb_dp_o, .usb_dp_oe(usb_oe), .usb_dm_i, .usb_dm_o, .usb_dm_oe(),
        .emmc_clk, .emmc_rst_n, .emmc_cmd_i, .emmc_cmd_o, .emmc_cmd_oe, .emmc_dat_i, .emmc_dat_o, .emmc_dat_oe,
        .poweroff, .reboot, .sys_code, .gpio_out, .gpio_oe, .gpio_in(gpio_pin));

    g1r1_mem_dpi u_mem (
        .clk, .rst_n, .req(mreq), .addr(maddr), .we(mwe), .be(mbe), .wdata(mwd),
        .gnt(mgnt), .rvalid(mrv), .rdata(mrd));
endmodule
`default_nettype wire
