// Simulation top for Verilator: the G1 SoC with the C++ DRAM model on its memory port.
`default_nettype none

module g1_sim_top (
    input  wire        clk,
    input  wire        rst_n,
    output wire        uart_tx_valid,
    output wire [7:0]  uart_tx_data,
    input  wire        uart_rx_valid,
    input  wire [7:0]  uart_rx_data,
    input  wire        rf_valid,
    input  wire signed [11:0] rf_i,
    input  wire signed [11:0] rf_q,
    output wire        poweroff,
    output wire        reboot,
    output wire [15:0] sys_code,
    output wire        dbg_retire,
    output wire [31:0] dbg_pc
);
    wire        mem_req, mem_we, mem_ack;
    wire [31:0] mem_addr, mem_wdata, mem_rdata;
    wire [3:0]  mem_be;
    wire [15:0] uart_divisor;
    wire [31:0] gpio_out;
    wire        i2s_bclk, i2s_lrclk, i2s_sdo, pdm_clk;
    reg         pdm_dat;
    reg  [31:0] i2s_rx_word;

    // PDM microphone model: first-order sigma-delta of a constant +0.5 level
    // (75 % ones), so the CIC output should settle at about +16384.
    reg pdm_clk_d;
    reg signed [17:0] sd_acc;
    always @(posedge clk) begin
        if (!rst_n) begin pdm_clk_d <= 1'b0; sd_acc <= 18'sd0; pdm_dat <= 1'b0; end
        else begin
            pdm_clk_d <= pdm_clk;
            if (pdm_clk && !pdm_clk_d) begin
                // feedback: +32767 when the last bit was 1, -32768 when 0
                if (sd_acc + 18'sd16384 - (pdm_dat ? 18'sd32767 : -18'sd32768) >= 0) begin
                    pdm_dat <= 1'b1;
                end else pdm_dat <= 1'b0;
                sd_acc <= sd_acc + 18'sd16384 - (pdm_dat ? 18'sd32767 : -18'sd32768);
            end
        end
    end

    // I2S receiver model (the codec / amplifier side): the last whole
    // non-silent frame {left, right} is returned to software on GPIO_IN.
    reg bclk_d, lr_d;
    reg [31:0] i2s_sr;
    always @(posedge clk) begin
        if (!rst_n) begin bclk_d <= 1'b0; lr_d <= 1'b0; i2s_sr <= 32'd0; i2s_rx_word <= 32'd0; end
        else begin
            bclk_d <= i2s_bclk;
            if (i2s_bclk && !bclk_d) begin
                i2s_sr <= {i2s_sr[30:0], i2s_sdo};
                lr_d   <= i2s_lrclk;
                if (lr_d && !i2s_lrclk && {i2s_sr[30:0], i2s_sdo} != 32'd0) i2s_rx_word <= {i2s_sr[30:0], i2s_sdo};
            end
        end
    end

    // power switch model: the baseband supply is good a few clocks after the request
    wire       bb_pwr, bb_clk_en, bb_rst_n, bb_iso;
    reg  [3:0] bb_ramp;
    always @(posedge clk) bb_ramp <= (rst_n && bb_pwr) ? {bb_ramp[2:0], 1'b1} : 4'd0;
    wire       bb_good = bb_ramp[3];

    aurora_g1_soc #(.BOOTROM_FILE("bootrom.hex"), .TICK_DIV(50)) u_soc (
        .clk(clk), .rst_n(rst_n),
        .mem_req(mem_req), .mem_addr(mem_addr), .mem_we(mem_we), .mem_be(mem_be),
        .mem_wdata(mem_wdata), .mem_ack(mem_ack), .mem_rdata(mem_rdata),
        .uart_tx_valid(uart_tx_valid), .uart_tx_data(uart_tx_data), .uart_tx_ready(1'b1),
        .uart_rx_valid(uart_rx_valid), .uart_rx_data(uart_rx_data), .uart_divisor(uart_divisor),
        .poweroff(poweroff), .reboot(reboot), .sys_code(sys_code),
        .gpio_out(gpio_out), .gpio_in(i2s_rx_word),
        .i2s_bclk(i2s_bclk), .i2s_lrclk(i2s_lrclk), .i2s_sdo(i2s_sdo), .pdm_clk(pdm_clk), .pdm_dat(pdm_dat),
        .rf_valid(rf_valid), .rf_i(rf_i), .rf_q(rf_q),
        .bb_pwr_req(bb_pwr), .bb_pwr_good(bb_good), .bb_clk_en(bb_clk_en), .bb_rst_n(bb_rst_n), .bb_iso(bb_iso),
        .dbg_retire(dbg_retire), .dbg_pc(dbg_pc)
    );

    g1_dram_dpi #(.LATENCY(1)) u_dram (
        .clk(clk), .rst_n(rst_n), .req(mem_req), .addr(mem_addr), .we(mem_we), .be(mem_be),
        .wdata(mem_wdata), .ack(mem_ack), .rdata(mem_rdata)
    );

    wire unused = |uart_divisor | |gpio_out | bb_clk_en | bb_rst_n | bb_iso;
endmodule

`default_nettype wire
