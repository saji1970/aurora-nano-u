// Simulation top: the chip with LiteDRAM and its DDR3 model in place of the RAM chips, and the HDMI
// block. Same ports as sim/g1r1_sim_top.sv, so the same C++ harness drives it. The harness's RAM
// (what --load put there) is copied into the DDR3 model before the chip starts.
`default_nettype none
module g1r1_sim_top #(parameter int CHIP_MHZ = 31) (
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
    import "DPI-C" function longint g1r1_mem_read(input int a);
    wire [31:0] gpio_pin = (gpio_oe & gpio_out) | (~gpio_oe & gpio_in);
    wire        mreq, mwe, mgnt, mrv, mtx;
    wire [31:0] maddr; wire [7:0] mbe; wire [63:0] mwd, mrd;
    assign      modem_tx_valid = mtx && mready;
    logic [12:0] mbaud;
    wire         mready = (mbaud == 13'd0);
    always_ff @(posedge clk)
        if (!rst_n) mbaud <= '0;
        else if (mtx && mready) mbaud <= 13'd4339;
        else if (!mready) mbaud <= mbaud - 13'd1;

    // ------------------------------------------------ copy what was loaded
    logic        started; logic [24:0] la; logic lreq; logic [63:0] ld; logic [31:0] laddr;
    wire         ready;
    always_ff @(posedge clk)
        if (!rst_n || !ready) begin started <= 1'b0; la <= '0; lreq <= 1'b0; end
        else if (!started && !(lreq && !mgnt)) begin
            automatic logic [24:0] a = la; automatic logic [63:0] d = '0;
            for (int i = 0; i < 2048 && a != 25'h100_0000 && d == '0; i++) begin d = g1r1_mem_read(32'h8000_0000 + {4'd0, a, 3'd0}); a = a + 25'd1; end
            la <= a; ld <= d; laddr <= 32'h7FFF_FFF8 + {4'd0, a, 3'd0}; lreq <= d != '0;
            if (d == '0 && a == 25'h100_0000) begin started <= 1'b1; $display("DDR3 model: loaded"); end
        end

    aurora_g1r1_soc #(.BOOTROM_FILE("bootrom.hex"), .TICK_DIV(CHIP_MHZ), .HYPERRAM(0)) u_soc (
        .clk, .rst_n(rst_n && started),
        .ram_phase(1'b0), .ram_rst_n, .ram_cs_n, .ram_ck, .ram_ck_n(), .ram_dq_o, .ram_dq_oe, .ram_dq_i,
        .ram_rwds_o, .ram_rwds_oe, .ram_rwds_i,
        .mem_req(mreq), .mem_addr(maddr), .mem_we(mwe), .mem_be(mbe), .mem_wdata(mwd),
        .mem_gnt(mgnt && started), .mem_rvalid(mrv), .mem_rdata(mrd),
        .uart_tx_valid, .uart_tx_data, .uart_tx_ready(1'b1), .uart_rx_valid, .uart_rx_data, .uart_divisor(),
        .modem_tx_valid(mtx), .modem_tx_data, .modem_tx_ready(mready), .modem_rx_valid, .modem_rx_data, .modem_divisor(), .modem_cts_n, .modem_rts_n,
        .sd_sck, .sd_mosi, .sd_miso, .sd_cs_n, .spi_sck, .spi_mosi, .spi_miso, .spi_cs_n,
        .disp_sck, .disp_cs_n, .disp_d_o, .disp_d_oe, .disp_d_i,
        .cam_xclk, .cam_pclk, .cam_vsync, .cam_href, .cam_data,
        .jtag_tck, .jtag_tms, .jtag_tdi, .jtag_trst_n, .jtag_tdo, .jtag_tdo_oe(), .scan_mode(1'b0),
        .i2s_bclk(), .i2s_lrclk(), .i2s_sdo(), .pdm_clk(), .pdm_dat(1'b0),
        .usb_clk, .usb_dp_i, .usb_dp_o, .usb_dp_oe(usb_oe), .usb_dm_i, .usb_dm_o, .usb_dm_oe(),
        .emmc_clk, .emmc_rst_n, .emmc_cmd_i, .emmc_cmd_o, .emmc_cmd_oe, .emmc_dat_i, .emmc_dat_o, .emmc_dat_oe,
        .poweroff, .reboot, .sys_code, .gpio_out, .gpio_oe, .gpio_in(gpio_pin));

    // the memory runs at twice the chip's clock here (on the board at 100 MHz, 3.2 times); bridge_tb.cpp tries clocks that do not fit together
    wire uclk = clk ^ ram_phase;
    logic [1:0] us, rs; always_ff @(posedge uclk) us <= {us[0], rst_n};
    wire rdy; always_ff @(posedge clk) rs <= {rs[0], rdy && rst_n};
    assign ready = rs[1];
    wire cv, cr, cw, wv, wr, rv, rr; wire [24:0] ca; wire [31:0] wm; wire [255:0] wd, rd;
    g1r1_litedram u_br (.clk, .rst_n(ready), .restart(reboot), .req(started ? mreq : lreq && ready), .addr(started ? maddr : laddr),
        .we(!started || mwe), .be(started ? mbe : 8'hFF), .wdata(started ? mwd : ld), .gnt(mgnt), .rvalid(mrv), .rdata(mrd),
        .uclk, .urst_n(rdy), .cmd_valid(cv), .cmd_ready(cr), .cmd_we(cw), .cmd_addr(ca),
        .wdata_valid(wv), .wdata_ready(wr), .wdata_we(wm), .wdata_data(wd), .rdata_valid(rv), .rdata_ready(rr), .rdata_data(rd));
    litedram_model u_ram (.clk(uclk), .rst_n(us[1]), .ready(rdy), .cmd_valid(cv), .cmd_ready(cr), .cmd_we(cw), .cmd_addr(ca),
        .wdata_valid(wv), .wdata_ready(wr), .wdata_we(wm), .wdata_data(wd), .rdata_valid(rv), .rdata_ready(rr), .rdata_data(rd));
endmodule
`default_nettype wire
