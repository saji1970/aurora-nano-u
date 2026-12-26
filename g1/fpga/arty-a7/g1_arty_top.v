// Aurora G1 revision 0 on a Digilent Arty A7-100T (Xilinx XC7A100T).
//
// Build "bram": the SoC with 256 KB of block RAM in place of DRAM, holding
// the bare-metal self test (or any firmware) from INIT_FILE. Console on the
// USB-UART at 115200 8N1, LEDs show GPIO and the test result.
//
// The Linux build swaps g1_sram for the board's 256 MB DDR3 through LiteDRAM
// (open-source DRAM controller); see fpga/arty-a7/README.md.
`default_nettype none

module g1_arty_top #(
    parameter FW_FILE = "tests.hex"
) (
    input  wire       CLK100MHZ,
    input  wire       ck_rst,          // red reset button, active low
    input  wire       uart_txd_in,     // from the USB-UART (PC -> FPGA)
    output wire       uart_rxd_out,    // to the USB-UART   (FPGA -> PC)
    input  wire [3:0] sw,
    output wire [3:0] led
);
    // ---------------- 100 MHz -> 50 MHz
    wire clk, clkfb, locked;
    MMCME2_BASE #(
        .CLKIN1_PERIOD(10.0), .CLKFBOUT_MULT_F(10.0), .DIVCLK_DIVIDE(1),
        .CLKOUT0_DIVIDE_F(20.0)
    ) u_mmcm (
        .CLKIN1(CLK100MHZ), .CLKFBIN(clkfb), .CLKFBOUT(clkfb), .CLKOUT0(clk),
        .LOCKED(locked), .PWRDWN(1'b0), .RST(1'b0),
        .CLKOUT0B(), .CLKOUT1(), .CLKOUT1B(), .CLKOUT2(), .CLKOUT2B(), .CLKOUT3(), .CLKOUT3B(),
        .CLKOUT4(), .CLKOUT5(), .CLKOUT6(), .CLKFBOUTB()
    );

    reg [3:0] rst_sh = 4'd0;
    always @(posedge clk) rst_sh <= {rst_sh[2:0], locked & ck_rst};
    wire rst_n = rst_sh[3];

    // ---------------- SoC
    wire        mem_req, mem_we, mem_ack;
    wire [31:0] mem_addr, mem_wdata, mem_rdata;
    wire [3:0]  mem_be;
    wire        tx_valid, tx_ready, rx_valid;
    wire [7:0]  tx_data, rx_data;
    wire [15:0] divisor, code;
    wire        poweroff, reboot, retire;
    wire [31:0] gpio_out, dbg_pc;

    wire bb_pwr;
    aurora_g1_soc #(.BOOTROM_FILE("bootrom.hex"), .TICK_DIV(50)) u_soc (
        .clk(clk), .rst_n(rst_n),
        .mem_req(mem_req), .mem_addr(mem_addr), .mem_we(mem_we), .mem_be(mem_be),
        .mem_wdata(mem_wdata), .mem_ack(mem_ack), .mem_rdata(mem_rdata),
        .uart_tx_valid(tx_valid), .uart_tx_data(tx_data), .uart_tx_ready(tx_ready),
        .uart_rx_valid(rx_valid), .uart_rx_data(rx_data), .uart_divisor(divisor),
        .poweroff(poweroff), .reboot(reboot), .sys_code(code),
        .gpio_out(gpio_out), .gpio_in({28'd0, sw}),
        .i2s_bclk(), .i2s_lrclk(), .i2s_sdo(), .pdm_clk(), .pdm_dat(1'b0),
        // no radio on this board: the 5G receiver sees silence, the slot supply is always good
        .rf_valid(1'b0), .rf_i(12'sd0), .rf_q(12'sd0),
        .bb_pwr_req(bb_pwr), .bb_pwr_good(bb_pwr), .bb_clk_en(), .bb_rst_n(), .bb_iso(),
        .dbg_retire(retire), .dbg_pc(dbg_pc)
    );

    g1_sram #(.WORDS(65536), .INIT_FILE(FW_FILE)) u_ram (
        .clk(clk), .rst_n(rst_n), .req(mem_req), .addr(mem_addr), .we(mem_we), .be(mem_be),
        .wdata(mem_wdata), .ack(mem_ack), .rdata(mem_rdata)
    );

    g1_uart_phy #(.DIV(434)) u_phy (
        .clk(clk), .rst_n(rst_n),
        .tx_valid(tx_valid), .tx_data(tx_data), .tx_ready(tx_ready),
        .rx_valid(rx_valid), .rx_data(rx_data),
        .txd(uart_rxd_out), .rxd(uart_txd_in)
    );

    // LEDs: GPIO, or the self-test result once software reports it
    //   pass (0x3333) = all on, fail (0xFAxx) = LED0 blinking pattern 0101
    assign led = !poweroff ? gpio_out[3:0] :
                 (code == 16'h3333 || code == 16'h5555) ? 4'b1111 : 4'b0101;
endmodule

`default_nettype wire
