// Aurora G1 SoC, revision 0 ("system island"): everything that is written
// from scratch and runs today.
//
//   R1 core (RV32IMA, M+U)  --+--> boot ROM      0x0000_1000  4 KB
//                             +--> CLINT         0x0200_0000  timer + soft IRQ
//                             +--> UART 16550    0x1000_0000  console
//                             +--> PLIC          0x0C00_0000  external interrupts
//                             +--> syscon/GPIO   0x1010_0000  power off, reboot, GPIO
//                             +--> audio         0x1020_0000  I2S out, PDM microphones
//                             +--> Aurora NPU    0x4000_0000  y = W x engine
//                             +--> GPU slot      0x4100_0000  control window (no GPU yet)
//                             +--> 5G modem      0x4200_0000  cell-search receiver, baseband slot
//                             +--> DRAM port     0x8000_0000  up to 1 GB, to the memory controller
//
// The full 6 nm G1 (application cluster, GPU, ISP, LPDDR5X) is described in
// docs/aurora-g1-soc-spec.md; this revision is the part that boots Linux in
// simulation and on an FPGA.
`default_nettype none

module aurora_g1_soc #(
    parameter BOOTROM_FILE = "bootrom.hex",
    parameter TICK_DIV     = 50          // clocks per mtime tick (50 MHz -> 1 MHz)
) (
    input  wire        clk,
    input  wire        rst_n,

    // DRAM port (to the memory controller / model)
    output wire        mem_req,
    output wire [31:0] mem_addr,
    output wire        mem_we,
    output wire [3:0]  mem_be,
    output wire [31:0] mem_wdata,
    input  wire        mem_ack,
    input  wire [31:0] mem_rdata,

    // console, byte side
    output wire        uart_tx_valid,
    output wire [7:0]  uart_tx_data,
    input  wire        uart_tx_ready,
    input  wire        uart_rx_valid,
    input  wire [7:0]  uart_rx_data,
    output wire [15:0] uart_divisor,

    // system
    output wire        poweroff,
    output wire        reboot,
    output wire [15:0] sys_code,
    output wire [31:0] gpio_out,
    input  wire [31:0] gpio_in,

    // audio
    output wire        i2s_bclk,
    output wire        i2s_lrclk,
    output wire        i2s_sdo,
    output wire        pdm_clk,
    input  wire        pdm_dat,

    // 5G receive samples from the RF transceiver: 12-bit I/Q, 7.68 Msps, synchronous to clk
    input  wire               rf_valid,
    input  wire signed [11:0] rf_i,
    input  wire signed [11:0] rf_q,
    // baseband slot power control
    output wire        bb_pwr_req,
    input  wire        bb_pwr_good,
    output wire        bb_clk_en,
    output wire        bb_rst_n,
    output wire        bb_iso,

    // debug / trace
    output wire        dbg_retire,
    output wire [31:0] dbg_pc
);
    // ------------------------------------------------------------ core
    wire        c_req, c_we, c_ack, c_err;
    wire [31:0] c_addr, c_wdata, c_rdata;
    wire [3:0]  c_be;
    wire        irq_timer, irq_soft;
    wire [63:0] mtime;
    wire        dbg_priv_m;
    wire        irq_ext;

    g1_rv32ima_core #(.RESET_PC(32'h0000_1000)) u_core (
        .clk(clk), .rst_n(rst_n),
        .bus_req(c_req), .bus_addr(c_addr), .bus_we(c_we), .bus_be(c_be), .bus_wdata(c_wdata),
        .bus_ack(c_ack), .bus_rdata(c_rdata), .bus_err(c_err),
        .irq_timer(irq_timer), .irq_soft(irq_soft), .irq_ext(irq_ext), .mtime(mtime),
        .dbg_retire(dbg_retire), .dbg_pc(dbg_pc), .dbg_priv_m(dbg_priv_m)
    );

    // ------------------------------------------------------------ bus
    localparam NS = 10;
    localparam [32*NS-1:0] BASE = {
        32'h4200_0000,   // 9 5G modem
        32'h1020_0000,   // 8 audio
        32'h0C00_0000,   // 7 PLIC
        32'h8000_0000,   // 6 DRAM
        32'h4100_0000,   // 5 GPU slot
        32'h4000_0000,   // 4 NPU
        32'h1010_0000,   // 3 syscon
        32'h1000_0000,   // 2 UART
        32'h0200_0000,   // 1 CLINT
        32'h0000_1000    // 0 boot ROM
    };
    localparam [32*NS-1:0] MASK = {
        32'hFFFF_0000,
        32'hFFFF_F000,
        32'hFFC0_0000,
        32'hC000_0000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_F000,
        32'hFFFF_0000,
        32'hFFFF_F000
    };

    wire [NS-1:0]    s_req, s_ack;
    wire [32*NS-1:0] s_rdata;
    wire [31:0]      s_addr, s_wdata;
    wire             s_we;
    wire [3:0]       s_be;

    g1_bus_decoder #(.NS(NS), .BASE(BASE), .MASK(MASK)) u_bus (
        .clk(clk), .rst_n(rst_n),
        .m_req(c_req), .m_addr(c_addr), .m_we(c_we), .m_be(c_be), .m_wdata(c_wdata),
        .m_ack(c_ack), .m_rdata(c_rdata), .m_err(c_err),
        .s_req(s_req), .s_addr(s_addr), .s_we(s_we), .s_be(s_be), .s_wdata(s_wdata),
        .s_ack(s_ack), .s_rdata(s_rdata)
    );

    // ------------------------------------------------------------ slaves
    g1_bootrom #(.INIT_FILE(BOOTROM_FILE)) u_rom (
        .clk(clk), .rst_n(rst_n), .req(s_req[0]), .addr(s_addr),
        .ack(s_ack[0]), .rdata(s_rdata[0*32 +: 32])
    );

    g1_clint #(.TICK_DIV(TICK_DIV)) u_clint (
        .clk(clk), .rst_n(rst_n), .req(s_req[1]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[1]), .rdata(s_rdata[1*32 +: 32]),
        .irq_timer(irq_timer), .irq_soft(irq_soft), .mtime_o(mtime)
    );

    wire uart_irq;
    g1_uart16550 u_uart (
        .clk(clk), .rst_n(rst_n), .req(s_req[2]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[2]), .rdata(s_rdata[2*32 +: 32]),
        .tx_valid(uart_tx_valid), .tx_data(uart_tx_data), .tx_ready(uart_tx_ready),
        .rx_valid(uart_rx_valid), .rx_data(uart_rx_data), .irq(uart_irq), .divisor(uart_divisor)
    );

    g1_syscon u_sys (
        .clk(clk), .rst_n(rst_n), .req(s_req[3]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[3]), .rdata(s_rdata[3*32 +: 32]),
        .poweroff(poweroff), .reboot(reboot), .code(sys_code), .gpio_out(gpio_out), .gpio_in(gpio_in)
    );

    wire npu_irq;
    g1_npu u_npu (
        .clk(clk), .rst_n(rst_n), .req(s_req[4]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[4]), .rdata(s_rdata[4*32 +: 32]), .irq(npu_irq)
    );

    wire gpu_irq;
    g1_gpu_slot u_gpu (
        .clk(clk), .rst_n(rst_n), .req(s_req[5]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[5]), .rdata(s_rdata[5*32 +: 32]), .irq(gpu_irq)
    );

    // DRAM goes out of the SoC to the memory controller
    assign mem_req       = s_req[6];
    assign mem_addr      = s_addr;
    assign mem_we        = s_we;
    assign mem_be        = s_be;
    assign mem_wdata     = s_wdata;
    assign s_ack[6]      = mem_ack;
    assign s_rdata[6*32 +: 32] = mem_rdata;

    // ------------------------------------------------------------ interrupts
    // PLIC sources: 1 UART, 2 NPU, 3 audio, 4 GPU, 5 modem
    wire audio_irq, modem_irq;
    g1_plic #(.NSRC(32)) u_plic (
        .clk(clk), .rst_n(rst_n), .req(s_req[7]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[7]), .rdata(s_rdata[7*32 +: 32]),
        .src({26'd0, modem_irq, gpu_irq, audio_irq, npu_irq, uart_irq, 1'b0}), .irq(irq_ext)
    );

    g1_audio u_audio (
        .clk(clk), .rst_n(rst_n), .req(s_req[8]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[8]), .rdata(s_rdata[8*32 +: 32]), .irq(audio_irq),
        .i2s_bclk(i2s_bclk), .i2s_lrclk(i2s_lrclk), .i2s_sdo(i2s_sdo),
        .pdm_clk(pdm_clk), .pdm_dat(pdm_dat)
    );

    // ------------------------------------------------------------ 5G modem subsystem
    g1_modem_ss u_modem (
        .clk(clk), .rst_n(rst_n), .req(s_req[9]), .addr(s_addr), .we(s_we), .be(s_be), .wdata(s_wdata),
        .ack(s_ack[9]), .rdata(s_rdata[9*32 +: 32]), .irq(modem_irq),
        .rf_valid(rf_valid), .rf_i(rf_i), .rf_q(rf_q),
        .bb_pwr_req(bb_pwr_req), .bb_pwr_good(bb_pwr_good), .bb_clk_en(bb_clk_en),
        .bb_rst_n(bb_rst_n), .bb_iso(bb_iso)
    );

    wire unused_dbg = dbg_priv_m;
endmodule

`default_nettype wire
