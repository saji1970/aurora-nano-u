// Aurora G1 SoC, revision 1: a single-board-computer class RISC-V SoC.
//
//   CVA6 RV64GC, Sv39 MMU, 16 KB I$ + 32 KB D$      (open source, OpenHW)
//     | AXI4, 64 bit
//   AXI bridge (bursts, atomics, LR/SC)             (ours)
//     |-- memory arbiter --> DRAM port, 64 bit      (ours; display, camera, USB and eMMC too)
//     '-- device bus, 32 bit
//           0x0001_0000  boot ROM            0x1030_0000  SPI (SD card)
//           0x0200_0000  CLINT               0x4000_0000  Aurora-Nano NPU
//           0x1031_0000  SPI (fingerprint or iris scanner)
//           0x0C00_0000  PLIC, M + S mode    0x4100_0000  GPU slot (empty)
//           0x1000_0000  UART0 console       0x4300_0000  display controller
//           0x1001_0000  UART1 5G modem      0x4301_0000  camera capture
//           0x1010_0000  system control, GPIO
//           0x1011_0000  GPIO, 32 pins with direction and interrupts
//           0x1020_0000  audio (I2S out, PDM microphones)
//           0x1040_0000  USB 1.1 host (OHCI), 5G modem data
//           0x1050_0000  eMMC host, built-in storage
//           0x1070_0000  SHA-256 and debug lock, for the boot ROM
//           0x4304_0000  NPU2, runs whole networks from RAM
//   DRAM: 0x8000_0000 cached, 0xC000_0000 the same bytes uncached (for DMA buffers)
//
// The 5G modem is a separate chip. Interrupts: 1 UART0, 2 NPU, 3 audio, 4 GPU,
// 5 SPI, 6 display, 7 camera, 8 UART1, 9 USB, 10 eMMC, 11 projector, 12 image, 13 NPU2, 14 GPIO,
// 15 SPI of the scanner.
`default_nettype none

module aurora_g1r1_soc #(
    parameter BOOTROM_FILE = "bootrom.hex",
    parameter KEY_FILE = "boot_key.hex",
    parameter TICK_DIV     = 48,              // clocks per timer tick (48 MHz -> 1 MHz)
    parameter bit HYPERRAM = 1                // 1: HyperBus RAM chips; 0: the 64-bit port, for a board's own DRAM controller
) (
    input  wire         clk,
    input  wire         rst_n,

    // RAM chips, see g1r1_hyperram.sv
    input  wire         ram_phase,            // clk, a quarter period late; FPGA and simulation only
    output wire         ram_rst_n,
    output wire  [1:0]  ram_cs_n,
    output wire         ram_ck,
    output wire         ram_ck_n,
    output wire  [7:0]  ram_dq_o,
    output wire         ram_dq_oe,
    input  wire  [7:0]  ram_dq_i,
    output wire         ram_rwds_o,
    output wire         ram_rwds_oe,
    input  wire         ram_rwds_i,

    // DRAM port instead of the RAM chips (HYPERRAM = 0), see g1r1_mem_arb.sv for
    // the protocol. Bit 30 of the address only selects the uncached alias and is
    // already removed here.
    output wire         mem_req,
    output wire  [31:0] mem_addr,
    output wire         mem_we,
    output wire  [7:0]  mem_be,
    output wire  [63:0] mem_wdata,
    input  wire         mem_gnt,
    input  wire         mem_rvalid,
    input  wire  [63:0] mem_rdata,

    // console and modem UARTs, byte side
    output wire         uart_tx_valid,
    output wire  [7:0]  uart_tx_data,
    input  wire         uart_tx_ready,
    input  wire         uart_rx_valid,
    input  wire  [7:0]  uart_rx_data,
    output wire  [15:0] uart_divisor,
    output wire         modem_tx_valid,
    output wire  [7:0]  modem_tx_data,
    input  wire         modem_tx_ready,
    input  wire         modem_rx_valid,
    input  wire  [7:0]  modem_rx_data,
    output wire  [15:0] modem_divisor,
    input  wire         modem_cts_n,
    output wire         modem_rts_n,

    // SD card (SPI mode)
    output wire         sd_sck,
    output wire         sd_mosi,
    input  wire         sd_miso,
    output wire         sd_cs_n,

    // fingerprint or iris scanner
    output wire         spi_sck,
    output wire         spi_mosi,
    input  wire         spi_miso,
    output wire         spi_cs_n,

    // built-in storage (eMMC)
    output wire         emmc_clk,
    output wire         emmc_rst_n,
    input  wire         emmc_cmd_i,
    output wire         emmc_cmd_o,
    output wire         emmc_cmd_oe,
    input  wire  [7:0]  emmc_dat_i,
    output wire  [7:0]  emmc_dat_o,
    output wire         emmc_dat_oe,

    // display. Serial: SPI or QSPI on D0 to D3. Parallel, if software switches the pins over: SCK = pixel
    // clock, CS_N = DE, D0 to D15 = RGB565 (D15 = highest bit of red), D16 = HSYNC, D17 = VSYNC
    output wire         disp_sck,
    output wire         disp_cs_n,
    output wire  [17:0] disp_d_o,
    output wire  [17:0] disp_d_oe,
    input  wire  [3:0]  disp_d_i,

    // camera
    output wire         cam_xclk,             // clk / 2
    input  wire         cam_pclk,
    input  wire         cam_vsync,
    input  wire         cam_href,
    input  wire  [7:0]  cam_data,

    // audio
    output wire         i2s_bclk,
    output wire         i2s_lrclk,
    output wire         i2s_sdo,
    output wire         pdm_clk,
    input  wire         pdm_dat,

    // USB host port; usb_clk is 48 MHz
    input  wire         usb_clk,
    input  wire         usb_dp_i,
    output wire         usb_dp_o,
    output wire         usb_dp_oe,
    input  wire         usb_dm_i,
    output wire         usb_dm_o,
    output wire         usb_dm_oe,

    input  wire         scan_mode,            // test of the finished chip, see g1r1_selftest.sv: resets come from rst_n alone

    // debug port, see g1r1_debug.sv
    input  wire         jtag_tck,
    input  wire         jtag_tms,
    input  wire         jtag_tdi,
    input  wire         jtag_trst_n,
    output wire         jtag_tdo,
    output wire         jtag_tdo_oe,

    // system
    output wire         poweroff,
    output wire         reboot,
    output wire  [15:0] sys_code,
    output wire  [31:0] gpio_out,
    output wire  [31:0] gpio_oe,
    input  wire  [31:0] gpio_in
);
    // ------------------------------------------------------------ CPU
    wire        awvalid, awready, awlock, wvalid, wready, wlast, bvalid, bready;
    wire        arvalid, arready, arlock, rvalid, rready, rlast;
    wire [4:0]  awid, bid, arid, rid;
    wire [63:0] awaddr, araddr, wdata, rdata;
    wire [7:0]  awlen, arlen, wstrb;
    wire [2:0]  awsize, arsize;
    wire [5:0]  awatop;
    wire [1:0]  bresp, rresp;
    wire [1:0]  irq_ext;
    wire        irq_timer, irq_soft, dbg_halt, dbg_reset;

    // `reboot` and the debugger restart the CPU and every device; DRAM contents stay.
    logic [3:0] rst_cnt;
    always_ff @(posedge clk)
        if (!rst_n || reboot || dbg_reset) rst_cnt <= 4'd0;
        else if (rst_cnt != 4'd15) rst_cnt <= rst_cnt + 4'd1;
    wire sys_rst_n = scan_mode ? rst_n : (rst_cnt == 4'd15);

    g1r1_cpu #(.RESET_PC(64'h0001_0000)) u_cpu (
        .clk, .rst_n(sys_rst_n),
        .irq_m_ext(irq_ext[0]), .irq_s_ext(irq_ext[1]), .irq_soft, .irq_timer, .debug_req(dbg_halt),
        .awvalid, .awready, .awid, .awaddr, .awlen, .awsize, .awlock, .awatop,
        .wvalid, .wready, .wdata, .wstrb, .wlast, .bvalid, .bready, .bid, .bresp,
        .arvalid, .arready, .arid, .araddr, .arlen, .arsize, .arlock,
        .rvalid, .rready, .rid, .rdata, .rresp, .rlast
    );

    // ------------------------------------------------------------ memory side
    localparam int NC = 9;                    // 0 RGB display, 1 camera, 2 USB, 3 eMMC, 4 CPU, 5 projector, 6 image block, 7 NPU2, 8 SHA-256
    wire  [NC-1:0]       c_req, c_we, c_gnt, c_rvalid;
    wire  [NC-1:0][31:0] c_addr;
    wire  [NC-1:0][7:0]  c_be;
    wire  [NC-1:0][63:0] c_wdata;
    wire  [63:0]         c_rdata;
    wire  [31:0]         arb_addr;
    wire                 arb_req, arb_gnt, arb_rvalid;
    wire  [63:0]         arb_rdata;
    localparam int NS = 22;                   // devices on the device bus
    wire [NS-1:0]       s_req, s_ack;
    wire [NS-1:0][31:0] s_rdata;
    wire [31:0]         s_addr, s_wdata;
    wire                s_we;
    wire [3:0]          s_be;

    g1r1_mem_arb #(.NC(NC)) u_arb (
        .clk, .rst_n(sys_rst_n),
        .c_req, .c_addr, .c_we, .c_be, .c_wdata, .c_gnt, .c_rvalid, .c_rdata,
        .m_req(arb_req), .m_addr(arb_addr), .m_we(mem_we), .m_be(mem_be), .m_wdata(mem_wdata),
        .m_gnt(arb_gnt), .m_rvalid(arb_rvalid), .m_rdata(arb_rdata)
    );
    assign mem_addr   = {arb_addr[31], 1'b0, arb_addr[29:0]};
    if (HYPERRAM) begin : g_ram
        assign mem_req = 1'b0;
        g1r1_hyperram u_ram (
            .clk, .rst_n, .flush(!sys_rst_n), .phase(ram_phase),
            .req(s_req[14]), .addr(s_addr), .we(s_we), .wdata(s_wdata), .ack(s_ack[14]), .rdata(s_rdata[14]),
            .m_req(arb_req), .m_addr(mem_addr), .m_we(mem_we), .m_be(mem_be), .m_wdata(mem_wdata),
            .m_gnt(arb_gnt), .m_rvalid(arb_rvalid), .m_rdata(arb_rdata),
            .ram_rst_n, .ram_cs_n, .ram_ck, .ram_ck_n, .ram_dq_o, .ram_dq_oe, .ram_dq_i,
            .ram_rwds_o, .ram_rwds_oe, .ram_rwds_i);
    end else begin : g_port
        assign mem_req = arb_req; assign arb_gnt = mem_gnt; assign arb_rvalid = mem_rvalid; assign arb_rdata = mem_rdata;
        logic nack; always_ff @(posedge clk) nack <= sys_rst_n && s_req[14] && !nack;   // reads as zero
        assign s_ack[14] = nack; assign s_rdata[14] = 32'd0;
        assign ram_rst_n = 1'b0; assign ram_cs_n = 2'b11; assign ram_ck = 1'b0; assign ram_ck_n = 1'b1;
        assign ram_dq_o = 8'd0; assign ram_dq_oe = 1'b0; assign ram_rwds_o = 1'b0; assign ram_rwds_oe = 1'b0;
    end
    assign c_we[0]    = 1'b0;
    assign c_be[0]    = 8'hFF;
    assign c_wdata[0] = 64'd0;
    assign c_we[1]    = 1'b1;
    assign c_be[1]    = 8'hFF;
    assign c_we[5]    = 1'b0;
    assign c_be[5]    = 8'hFF;
    assign c_wdata[5] = 64'd0;

    // ------------------------------------------------------------ AXI bridge
    wire        d_req, d_we, d_ack, d_err;
    wire [31:0] d_addr, d_wdata, d_rdata;
    wire [3:0]  d_be;

    // The reservation compares DRAM addresses with the alias bit removed.
    // At most one client is granted per clock.
    wire        dma_we    = c_gnt[1] || (c_gnt[2] && c_we[2]) || (c_gnt[3] && c_we[3]) || (c_gnt[6] && c_we[6]) || (c_gnt[7] && c_we[7]);
    wire [31:0] dma_addr  = c_gnt[1] ? c_addr[1] : c_gnt[2] ? c_addr[2] : c_gnt[3] ? c_addr[3] : c_gnt[6] ? c_addr[6] : c_addr[7];
    wire [31:0] dma_snoop = {dma_addr[31], 1'b0, dma_addr[29:0]};
    g1r1_axi_bridge u_bridge (
        .clk, .rst_n(sys_rst_n),
        .awvalid, .awready, .awid, .awaddr, .awlen, .awsize, .awlock, .awatop,
        .wvalid, .wready, .wdata, .wstrb, .wlast, .bvalid, .bready, .bid, .bresp,
        .arvalid, .arready, .arid, .araddr, .arlen, .arsize, .arlock,
        .rvalid, .rready, .rid, .rdata, .rresp, .rlast,
        .m_req(c_req[4]), .m_addr(c_addr[4]), .m_we(c_we[4]), .m_be(c_be[4]), .m_wdata(c_wdata[4]),
        .m_gnt(c_gnt[4]), .m_rvalid(c_rvalid[4]), .m_rdata(c_rdata),
        .snoop_we(dma_we), .snoop_addr(dma_snoop),
        .d_req, .d_addr, .d_we, .d_be, .d_wdata, .d_ack, .d_rdata, .d_err
    );

    // ------------------------------------------------------------ device bus
    localparam logic [32*NS-1:0] BASE = {
        32'h1031_0000,   // 21 SPI of the scanner
        32'h1070_0000,   // 20 SHA-256 and debug lock
        32'h4304_0000,   // 19 NPU2
        32'h0000_0000,   // 18 debug module
        32'h1011_0000,   // 17 GPIO
        32'h4303_0000,   // 16 image block
        32'h4302_0000,   // 15 projector
        32'h1060_0000,   // 14 RAM controller
        32'h1050_0000,   // 13 eMMC
        32'h1040_0000,   // 12 USB
        32'h4301_0000,   // 11 camera
        32'h4300_0000,   // 10 display
        32'h1030_0000,   // 9 SPI
        32'h1001_0000,   // 8 UART1 (modem)
        32'h1020_0000,   // 7 audio
        32'h0C00_0000,   // 6 PLIC
        32'h4100_0000,   // 5 GPU slot
        32'h4000_0000,   // 4 NPU
        32'h1010_0000,   // 3 syscon
        32'h1000_0000,   // 2 UART0
        32'h0200_0000,   // 1 CLINT
        32'h0001_0000    // 0 boot ROM
    };
    localparam logic [32*NS-1:0] MASK = {
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000, 32'hFFFF_F000, 32'hFFFF_F000, 32'hFFFF_F000, 32'hFFFF_F000,
        32'hFC00_0000,
        32'hFFFF_F000, 32'hFFFF_F000, 32'hFFFF_F000, 32'hFFFF_F000,
        32'hFFFF_0000,
        32'hFFFF_E000
    };

    g1_bus_decoder #(.NS(NS), .BASE(BASE), .MASK(MASK)) u_bus (
        .clk, .rst_n(sys_rst_n),
        .m_req(d_req), .m_addr(d_addr), .m_we(d_we), .m_be(d_be), .m_wdata(d_wdata),
        .m_ack(d_ack), .m_rdata(d_rdata), .m_err(d_err),
        .s_req, .s_addr, .s_we, .s_be, .s_wdata, .s_ack, .s_rdata
    );

    // Byte-register devices (the UARTs) take the byte from the address; the
    // bridge gives word addresses, so rebuild the low bits from the strobes.
    logic [1:0] lane;
    always_comb
        casez (s_be)
            4'b???1: lane = 2'd0;
            4'b??10: lane = 2'd1;
            4'b?100: lane = 2'd2;
            default: lane = 2'd3;
        endcase
    wire [31:0] b_addr = {s_addr[31:2], lane};

    // ------------------------------------------------------------ devices
    wire [6:0]  key_word;
    wire [31:0] key_data;
    wire        key_debug;
    g1r1_key #(.KEY_FILE(KEY_FILE)) u_key (.word(key_word), .data(key_data), .debug_open(key_debug));
    g1r1_bootrom #(.INIT_FILE(BOOTROM_FILE)) u_rom (
        .clk, .rst_n(sys_rst_n), .req(s_req[0]), .addr(s_addr), .key_word, .key_data, .ack(s_ack[0]), .rdata(s_rdata[0]));

    wire [63:0] mtime;
    g1_clint #(.TICK_DIV(TICK_DIV)) u_clint (
        .clk, .rst_n(sys_rst_n), .req(s_req[1]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[1]), .rdata(s_rdata[1]), .irq_timer, .irq_soft, .mtime_o(mtime));

    wire uart0_irq, uart1_irq;
    g1r1_uart16550 u_uart0 (
        .clk, .rst_n(sys_rst_n), .req(s_req[2]), .addr(b_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[2]), .rdata(s_rdata[2]),
        .tx_valid(uart_tx_valid), .tx_data(uart_tx_data), .tx_ready(uart_tx_ready),
        .rx_valid(uart_rx_valid), .rx_data(uart_rx_data), .cts_n(1'b0), .rts_n(), .irq(uart0_irq), .divisor(uart_divisor));
    g1r1_uart16550 u_uart1 (
        .clk, .rst_n(sys_rst_n), .req(s_req[8]), .addr(b_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[8]), .rdata(s_rdata[8]),
        .tx_valid(modem_tx_valid), .tx_data(modem_tx_data), .tx_ready(modem_tx_ready),
        .rx_valid(modem_rx_valid), .rx_data(modem_rx_data), .cts_n(modem_cts_n), .rts_n(modem_rts_n), .irq(uart1_irq), .divisor(modem_divisor));

    // The system controller resets only with the pin, so a reboot can be seen.
    g1_syscon u_sys (
        .clk, .rst_n, .req(s_req[3]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[3]), .rdata(s_rdata[3]),
        .poweroff, .reboot, .code(sys_code), .gpio_out(), .gpio_in);     // here only for the boot pins

    // Outputs from reset on, all low: modem DTR, power key and reset, speaker, camera supply
    // and reset, projector reset (13 to 19). All others start as inputs.
    wire gpio_irq;
    g1r1_gpio #(.OUTPUTS(32'h000F_E000)) u_gpio (
        .clk, .rst_n(sys_rst_n), .req(s_req[17]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[17]), .rdata(s_rdata[17]), .irq(gpio_irq), .gpio_out, .gpio_oe, .gpio_in);

    // Only the boot ROM uses this: hash of what it loaded, and the lock of the debug port
    wire dbg_open;
    assign c_we[8] = 1'b0; assign c_be[8] = 8'hFF; assign c_wdata[8] = 64'd0;
    g1r1_secure u_secure (
        .sample(key_debug), .clk, .rst_n(sys_rst_n), .por_n(rst_n), .req(s_req[20]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[20]), .rdata(s_rdata[20]),
        .m_req(c_req[8]), .m_addr(c_addr[8]), .m_gnt(c_gnt[8]), .m_rvalid(c_rvalid[8]), .m_rdata(c_rdata), .debug_open(dbg_open));

    g1r1_debug u_debug (
        .clk, .rst_n, .open(dbg_open), .req(s_req[18]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[18]), .rdata(s_rdata[18]), .halt(dbg_halt), .sys_reset(dbg_reset),
        .tck(jtag_tck), .tms(jtag_tms), .tdi(jtag_tdi), .trst_n(jtag_trst_n), .tdo(jtag_tdo), .tdo_oe(jtag_tdo_oe));

    wire npu_irq, gpu_irq, audio_irq, spi_irq, dsp_irq, cam_irq, usb_irq, emmc_irq, pnl_irq, img_irq, npu2_irq, spi2_irq;
    g1_npu u_npu (
        .clk, .rst_n(sys_rst_n), .req(s_req[4]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[4]), .rdata(s_rdata[4]), .irq(npu_irq));
    g1_gpu_slot u_gpu (
        .clk, .rst_n(sys_rst_n), .req(s_req[5]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[5]), .rdata(s_rdata[5]), .irq(gpu_irq));

    g1r1_plic #(.NSRC(32), .NCTX(2)) u_plic (
        .clk, .rst_n(sys_rst_n), .req(s_req[6]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[6]), .rdata(s_rdata[6]),
        .src({16'd0, spi2_irq, gpio_irq, npu2_irq, img_irq, pnl_irq, emmc_irq, usb_irq, uart1_irq, cam_irq, dsp_irq, spi_irq, gpu_irq, audio_irq, npu_irq, uart0_irq, 1'b0}),
        .irq(irq_ext));

    g1_audio u_audio (
        .clk, .rst_n(sys_rst_n), .req(s_req[7]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[7]), .rdata(s_rdata[7]), .irq(audio_irq),
        .i2s_bclk, .i2s_lrclk, .i2s_sdo, .pdm_clk, .pdm_dat);

    g1r1_spi u_spi (
        .clk, .rst_n(sys_rst_n), .req(s_req[9]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[9]), .rdata(s_rdata[9]), .irq(spi_irq),
        .sck(sd_sck), .mosi(sd_mosi), .miso(sd_miso), .cs_n(sd_cs_n));

    g1r1_spi u_spi2 (
        .clk, .rst_n(sys_rst_n), .req(s_req[21]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[21]), .rdata(s_rdata[21]), .irq(spi2_irq),
        .sck(spi_sck), .mosi(spi_mosi), .miso(spi_miso), .cs_n(spi_cs_n));

    // the two display ports share the pins
    wire        rgb_on, pix_clk, pix_de, pix_hsync, pix_vsync, ser_sck, ser_cs_n;
    wire [15:0] pix_rgb;
    wire [3:0]  ser_o, ser_oe;
    wire        ser_dir, ser_dir_en;          // for a level shifter: which way D1 points, on D4
    assign disp_sck  = rgb_on ? pix_clk : ser_sck;
    assign disp_cs_n = rgb_on ? pix_de : ser_cs_n;
    assign disp_d_o  = rgb_on ? {pix_vsync, pix_hsync, pix_rgb} : {13'd0, ser_dir, ser_o};
    assign disp_d_oe = rgb_on ? 18'h3FFFF : {13'd0, ser_dir_en, ser_oe};       // D4 to D17 are switched off unless used
    g1r1_panel u_panel (
        .clk, .rst_n(sys_rst_n), .req(s_req[15]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[15]), .rdata(s_rdata[15]), .irq(pnl_irq),
        .m_req(c_req[5]), .m_addr(c_addr[5]), .m_gnt(c_gnt[5]), .m_rvalid(c_rvalid[5]), .m_rdata(c_rdata),
        .disp_sck(ser_sck), .disp_cs_n(ser_cs_n), .disp_d_o(ser_o), .disp_d_oe(ser_oe), .disp_d_i,
        .disp_dir(ser_dir), .disp_dir_en(ser_dir_en));

    g1r1_image u_image (
        .clk, .rst_n(sys_rst_n), .req(s_req[16]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[16]), .rdata(s_rdata[16]), .irq(img_irq),
        .m_req(c_req[6]), .m_addr(c_addr[6]), .m_we(c_we[6]), .m_be(c_be[6]), .m_wdata(c_wdata[6]),
        .m_gnt(c_gnt[6]), .m_rvalid(c_rvalid[6]), .m_rdata(c_rdata));

    g1_npu2 u_npu2 (
        .clk, .rst_n(sys_rst_n), .req(s_req[19]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[19]), .rdata(s_rdata[19]), .irq(npu2_irq),
        .m_req(c_req[7]), .m_addr(c_addr[7]), .m_we(c_we[7]), .m_be(c_be[7]), .m_wdata(c_wdata[7]),
        .m_gnt(c_gnt[7]), .m_rvalid(c_rvalid[7]), .m_rdata(c_rdata));

    g1r1_display u_display (
        .clk, .rst_n(sys_rst_n), .req(s_req[10]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[10]), .rdata(s_rdata[10]), .irq(dsp_irq),
        .m_req(c_req[0]), .m_addr(c_addr[0]), .m_gnt(c_gnt[0]), .m_rvalid(c_rvalid[0]), .m_rdata(c_rdata),
        .on_pins(rgb_on), .pix_clk, .pix_de, .pix_hsync, .pix_vsync, .pix_rgb);

    g1r1_camera u_camera (
        .clk, .rst_n(sys_rst_n), .req(s_req[11]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[11]), .rdata(s_rdata[11]), .irq(cam_irq),
        .m_req(c_req[1]), .m_addr(c_addr[1]), .m_wdata(c_wdata[1]), .m_gnt(c_gnt[1]),
        .cam_xclk, .cam_pclk, .cam_vsync, .cam_href, .cam_data);

    g1r1_usb u_usb (
        .clk, .rst_n(sys_rst_n), .usb_clk,
        .req(s_req[12]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[12]), .rdata(s_rdata[12]), .irq(usb_irq),
        .m_req(c_req[2]), .m_addr(c_addr[2]), .m_we(c_we[2]), .m_be(c_be[2]), .m_wdata(c_wdata[2]),
        .m_gnt(c_gnt[2]), .m_rvalid(c_rvalid[2]), .m_rdata(c_rdata),
        .usb_dp_i, .usb_dp_o, .usb_dp_oe, .usb_dm_i, .usb_dm_o, .usb_dm_oe);

    g1r1_emmc u_emmc (
        .clk, .rst_n(sys_rst_n), .req(s_req[13]), .addr(s_addr), .we(s_we), .wdata(s_wdata),
        .ack(s_ack[13]), .rdata(s_rdata[13]), .irq(emmc_irq),
        .m_req(c_req[3]), .m_addr(c_addr[3]), .m_we(c_we[3]), .m_be(c_be[3]), .m_wdata(c_wdata[3]),
        .m_gnt(c_gnt[3]), .m_rvalid(c_rvalid[3]), .m_rdata(c_rdata),
        .emmc_clk, .emmc_rst_n, .emmc_cmd_i, .emmc_cmd_o, .emmc_cmd_oe, .emmc_dat_i, .emmc_dat_o, .emmc_dat_oe);
endmodule

`default_nettype wire
