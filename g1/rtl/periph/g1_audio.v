// Aurora G1 audio subsystem, revision 0.
//
//   * I2S transmitter for the speaker amplifier / audio codec: 16-bit stereo,
//     32-entry sample FIFO, BCLK = clk / (2 * BCLK_DIV), LRCLK = BCLK / 32.
//   * PDM microphone receiver for the glasses' digital MEMS microphones:
//     PDM clock = clk / (2 * PDM_DIV), 4th-order CIC filter decimating by 64,
//     16-bit samples into a 32-entry FIFO (3.072 MHz PDM -> 48 kHz).
//
// Registers (0x1020_0000):
//   0x00 CTRL     [0] TX enable [1] RX enable [2] TX IRQ (FIFO < 16) [3] RX IRQ (FIFO >= 16)
//   0x04 STATUS   [5:0] TX level  [21:16] RX level
//   0x08 TXDATA   write {left[31:16], right[15:0]}
//   0x0C RXDATA   read one 16-bit sample (sign-extended), 0 if empty
//   0x10 BCLKDIV  [15:0]          0x14 PDMDIV [15:0]
//   0x18 ID       "AUD0"
// The audio DSP of the full G1 (keyword spotting, beamforming, echo
// cancellation) reads these FIFOs; see docs/aurora-g1-platform.md.
`default_nettype none

module g1_audio (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        req,
    input  wire [31:0] addr,
    input  wire        we,
    input  wire [3:0]  be,
    input  wire [31:0] wdata,
    output reg         ack,
    output reg  [31:0] rdata,
    output wire        irq,
    // I2S out
    output reg         i2s_bclk,
    output reg         i2s_lrclk,
    output reg         i2s_sdo,
    // PDM microphone
    output reg         pdm_clk,
    input  wire        pdm_dat
);
    reg [3:0]  ctrl;
    reg [15:0] bclk_div, pdm_div;

    // ---------------- TX FIFO
    reg [31:0] txf [0:31];
    reg [4:0]  tx_wp, tx_rp;
    reg [5:0]  tx_lvl;
    // ---------------- RX FIFO
    reg [15:0] rxf [0:31];
    reg [4:0]  rx_wp, rx_rp;
    reg [5:0]  rx_lvl;

    assign irq = (ctrl[2] && ctrl[0] && tx_lvl < 6'd16) || (ctrl[3] && rx_lvl >= 6'd16);

    wire acc     = req && !ack;
    wire tx_push = acc && we && addr[4:2] == 3'd2 && tx_lvl != 6'd32;
    wire rx_pop  = acc && !we && addr[4:2] == 3'd3 && rx_lvl != 6'd0;
    reg  tx_pop, rx_push;
    reg  [15:0] rx_sample;

    always @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= 32'd0; ctrl <= 4'd0; bclk_div <= 16'd16; pdm_div <= 16'd8;
            tx_wp <= 5'd0; tx_rp <= 5'd0; tx_lvl <= 6'd0; rx_wp <= 5'd0; rx_rp <= 5'd0; rx_lvl <= 6'd0;
        end else begin
            ack <= acc;
            if (acc) begin
                case (addr[4:2])
                    3'd0: rdata <= {28'd0, ctrl};
                    3'd1: rdata <= {10'd0, rx_lvl, 10'd0, tx_lvl};
                    3'd3: rdata <= rx_lvl != 6'd0 ? {{16{rxf[rx_rp][15]}}, rxf[rx_rp]} : 32'd0;
                    3'd4: rdata <= {16'd0, bclk_div};
                    3'd5: rdata <= {16'd0, pdm_div};
                    3'd6: rdata <= 32'h3044_5541;   // "AUD0"
                    default: rdata <= 32'd0;
                endcase
                if (we) begin
                    case (addr[4:2])
                        3'd0: ctrl <= wdata[3:0];
                        3'd4: bclk_div <= (wdata[15:0] == 16'd0) ? 16'd1 : wdata[15:0];
                        3'd5: pdm_div  <= (wdata[15:0] == 16'd0) ? 16'd1 : wdata[15:0];
                        default: ;
                    endcase
                end
            end
            if (tx_push) begin txf[tx_wp] <= wdata; tx_wp <= tx_wp + 5'd1; end
            if (tx_pop) tx_rp <= tx_rp + 5'd1;
            tx_lvl <= tx_lvl + {5'd0, tx_push} - {5'd0, tx_pop};
            if (rx_push) begin rxf[rx_wp] <= rx_sample; rx_wp <= rx_wp + 5'd1; end
            if (rx_pop) rx_rp <= rx_rp + 5'd1;
            rx_lvl <= rx_lvl + {5'd0, rx_push} - {5'd0, rx_pop};
        end
    end

    // ---------------- I2S transmitter (data changes on BCLK falling edge)
    reg [15:0] b_cnt;
    reg [4:0]  bit_i;          // 0..31 within the frame, MSB of left first
    reg [31:0] frame;
    always @(posedge clk) begin
        tx_pop <= 1'b0;
        if (!rst_n || !ctrl[0]) begin
            b_cnt <= 16'd0; bit_i <= 5'd0; frame <= 32'd0;
            i2s_bclk <= 1'b0; i2s_lrclk <= 1'b0; i2s_sdo <= 1'b0;
        end else if (b_cnt == bclk_div - 16'd1) begin
            b_cnt <= 16'd0;
            i2s_bclk <= !i2s_bclk;
            if (i2s_bclk) begin                       // falling edge: next bit
                // bit_i counts falling edges 0..31. LRCLK goes low (left) at
                // edge 31 and high (right) at edge 15; each MSB follows one
                // BCLK later, as I2S requires.
                i2s_sdo <= frame[5'd31 - bit_i];
                if (bit_i == 5'd31) begin
                    i2s_lrclk <= 1'b0;
                    if (tx_lvl != 6'd0) begin frame <= txf[tx_rp]; tx_pop <= 1'b1; end
                    else frame <= 32'd0;              // underrun: silence
                end else if (bit_i == 5'd15)
                    i2s_lrclk <= 1'b1;
                bit_i <= bit_i + 5'd1;
            end
        end else b_cnt <= b_cnt + 16'd1;
    end

    // ---------------- PDM receiver + CIC (N = 4, R = 64)
    localparam W = 26;
    reg [15:0] p_cnt;
    reg signed [W-1:0] i1, i2, i3, i4, c1, c2, c3, d1, d2, d3, d4;
    reg [5:0] dec;
    always @(posedge clk) begin
        rx_push <= 1'b0;
        if (!rst_n || !ctrl[1]) begin
            p_cnt <= 16'd0; pdm_clk <= 1'b0; dec <= 6'd0;
            i1 <= 0; i2 <= 0; i3 <= 0; i4 <= 0; d1 <= 0; d2 <= 0; d3 <= 0; d4 <= 0;
            c1 <= 0; c2 <= 0; c3 <= 0; rx_sample <= 16'd0;
        end else if (p_cnt == pdm_div - 16'd1) begin
            p_cnt <= 16'd0;
            pdm_clk <= !pdm_clk;
            if (pdm_clk) begin                        // sample on the falling edge (left mic)
                i1 <= i1 + (pdm_dat ? 26'sd1 : -26'sd1);
                i2 <= i2 + i1;
                i3 <= i3 + i2;
                i4 <= i4 + i3;
                dec <= dec + 6'd1;
                if (dec == 6'd63) begin
                    // comb section at the decimated rate
                    c1 <= i4 - d1;  d1 <= i4;
                    c2 <= c1 - d2;  d2 <= c1;
                    c3 <= c2 - d3;  d3 <= c2;
                    rx_sample <= (c3 - d4) >>> 9;     // gain 64^4 = 2^24 -> 16 bits
                    d4 <= c3;
                    if (rx_lvl != 6'd32) rx_push <= 1'b1;
                end
            end
        end else p_cnt <= p_cnt + 16'd1;
    end
endmodule

`default_nettype wire
