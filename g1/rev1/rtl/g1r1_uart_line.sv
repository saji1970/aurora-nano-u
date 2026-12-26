// Aurora G1 rev 1: serial line of a UART, 8 data bits, no parity, one stop bit. The UART
// itself (g1r1_uart16550) handles whole bytes; this makes the pin signals of them.
// One bit lasts 16 x divisor clocks, as in a 16550.
`default_nettype none

module g1r1_uart_line (
    input  wire         clk,
    input  wire         rst_n,
    input  wire  [15:0] divisor,
    input  wire         tx_valid,
    input  wire  [7:0]  tx_data,
    output wire         tx_ready,
    output logic        rx_valid,
    output logic [7:0]  rx_data,
    output logic        txd,
    input  wire         rxd                   // may change at any time
);
    wire  [19:0] bit_time = {divisor, 4'd0};
    logic [8:0]  tsh, rsh;
    logic [3:0]  tn, rn;                      // bits left
    logic [19:0] tc, rc;
    logic [2:0]  rs;
    assign tx_ready = tn == 4'd0;
    always_ff @(posedge clk) begin
        rx_valid <= 1'b0; rs <= {rs[1:0], rxd};
        if (!rst_n) begin
            txd <= 1'b1; tn <= '0; rn <= '0; rs <= '1; rx_data <= '0;
        end else begin
            // send: the start bit goes out at once
            if (tn == 4'd0) begin
                if (tx_valid) begin txd <= 1'b0; tsh <= {1'b1, tx_data}; tn <= 4'd10; tc <= bit_time - 20'd1; end
            end else if (tc != '0) tc <= tc - 20'd1;
            else begin
                tc <= bit_time - 20'd1; tn <= tn - 4'd1;
                if (tn != 4'd1) begin txd <= tsh[0]; tsh <= {1'b1, tsh[8:1]}; end
            end
            // receive: look at the middle of every bit
            if (rn == 4'd0) begin
                if (rs[2] && !rs[1]) begin rn <= 4'd10; rc <= {1'b0, bit_time[19:1]}; end
            end else if (rc != '0) rc <= rc - 20'd1;
            else begin
                rc <= bit_time - 20'd1; rn <= rn - 4'd1; rsh <= {rs[1], rsh[8:1]};
                if (rn == 4'd10 && rs[1]) rn <= 4'd0;                       // only a spike
                if (rn == 4'd1 && rs[1]) begin rx_valid <= 1'b1; rx_data <= rsh[8:1]; end
            end
        end
    end
endmodule

`default_nettype wire
