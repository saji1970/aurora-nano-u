// 8N1 serial line for the console UART on FPGA boards (start bit, 8 data
// bits LSB first, stop bit). DIV = clock / baud, e.g. 50 MHz / 115200 = 434.
`default_nettype none

module g1_uart_phy #(
    parameter DIV = 434
) (
    input  wire       clk,
    input  wire       rst_n,
    // byte side (from/to g1_uart16550)
    input  wire       tx_valid,
    input  wire [7:0] tx_data,
    output wire       tx_ready,
    output reg        rx_valid,
    output reg  [7:0] rx_data,
    // pins
    output reg        txd,
    input  wire       rxd
);
    // ---------------- transmit
    reg [9:0]  tx_sh;
    reg [3:0]  tx_bits;
    reg [15:0] tx_cnt;
    assign tx_ready = (tx_bits == 4'd0);
    always @(posedge clk) begin
        if (!rst_n) begin
            txd <= 1'b1; tx_sh <= 10'h3FF; tx_bits <= 4'd0; tx_cnt <= 16'd0;
        end else if (tx_bits == 4'd0) begin
            if (tx_valid) begin tx_sh <= {1'b1, tx_data, 1'b0}; tx_bits <= 4'd10; tx_cnt <= 16'd0; end
        end else if (tx_cnt == 16'd0) begin
            txd <= tx_sh[0]; tx_sh <= {1'b1, tx_sh[9:1]};
            tx_cnt <= DIV - 1; tx_bits <= tx_bits - 4'd1;
        end else tx_cnt <= tx_cnt - 16'd1;
    end

    // ---------------- receive (sample in the middle of each bit)
    reg [2:0]  rx_sync;
    reg [3:0]  rx_bits;
    reg [15:0] rx_cnt;
    reg [7:0]  rx_sh;
    wire rxs = rx_sync[2];
    always @(posedge clk) begin
        if (!rst_n) begin
            rx_sync <= 3'b111; rx_bits <= 4'd0; rx_cnt <= 16'd0; rx_sh <= 8'd0;
            rx_valid <= 1'b0; rx_data <= 8'd0;
        end else begin
            rx_sync  <= {rx_sync[1:0], rxd};
            rx_valid <= 1'b0;
            if (rx_bits == 4'd0) begin
                if (!rxs) begin rx_bits <= 4'd10; rx_cnt <= DIV / 2; end
            end else if (rx_cnt == 16'd0) begin
                rx_cnt <= DIV - 1;
                rx_bits <= rx_bits - 4'd1;
                if (rx_bits == 4'd10) begin
                    if (rxs) rx_bits <= 4'd0;               // false start bit
                end else if (rx_bits == 4'd1) begin
                    if (rxs) begin rx_valid <= 1'b1; rx_data <= rx_sh; end
                end else rx_sh <= {rxs, rx_sh[7:1]};
            end else rx_cnt <= rx_cnt - 16'd1;
        end
    end
endmodule

`default_nettype wire
