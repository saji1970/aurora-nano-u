// Aurora G1 rev 1: 32 general pins with direction and interrupts. The registers are
// those of the DesignWare APB GPIO, port A, so Linux runs it with its stock driver
// (snps,dw-apb-gpio), and with that buttons (gpio-keys) and I2C (i2c-gpio).
//
//   0x00 OUT      output value              0x04 DIR      1 = output
//   0x30 INTEN    1 = pin gives interrupts  0x34 INTMASK  1 = masked
//   0x38 INTTYPE  1 = edge, 0 = level       0x3C INTPOL   1 = rising or high
//   0x40 INTSTAT  after the mask            0x44 INTRAW   before the mask
//   0x48 DEBOUNCE 1 = must be steady for 2^DEB clocks (5.5 ms at 48 MHz)
//   0x4C EOI      write 1 to clear an edge  0x50 IN       pin values
// There is one interrupt line for all pins. Pins pass two flip-flops here, so they
// may change at any time.
`default_nettype none

module g1r1_gpio #(
    parameter logic [31:0] OUTPUTS = 32'd0,   // pins that are outputs, low, from reset on
    parameter int          DEB     = 18
) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [31:0] wdata,
    output logic        ack,
    output logic [31:0] rdata,
    output wire         irq,
    output logic [31:0] gpio_out,
    output logic [31:0] gpio_oe,
    input  wire  [31:0] gpio_in
);
    logic [31:0] inten, mask, edges, pol, deb, s1, s2, tick0, tick1, val, val_d, pend;
    logic [DEB-2:0] cnt;
    // a debounced pin changes only when two looks, half the time apart, and now agree
    wire  [31:0] calm  = ~(tick0 ^ tick1) & ~(tick0 ^ s2);
    wire  [31:0] clean = (deb & ((calm & s2) | (~calm & val))) | (~deb & s2);
    wire  [31:0] rise  = val & ~val_d, fall = ~val & val_d;
    wire  [31:0] hit   = (pol & rise) | (~pol & fall);
    wire  [31:0] raw   = inten & ((edges & pend) | (~edges & ~(val ^ pol)));
    assign irq = |(raw & ~mask);
    wire acc = req && !ack;
    wire [31:0] eoi = (acc && we && addr[6:2] == 5'h13) ? wdata : 32'd0;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= '0; gpio_out <= '0; gpio_oe <= OUTPUTS;
            {inten, mask, edges, pol, deb, pend, s1, s2, tick0, tick1, val, val_d} <= '0; cnt <= '0;
        end else begin
            s1 <= gpio_in; s2 <= s1; cnt <= cnt + 1'b1;
            if (cnt == '0) begin tick0 <= s2; tick1 <= tick0; end
            val <= clean; val_d <= val;
            pend <= (pend & ~eoi) | (hit & edges & inten);
            ack <= acc;
            if (acc) begin
                case (addr[6:2])
                    5'h00: rdata <= gpio_out;
                    5'h01: rdata <= gpio_oe;
                    5'h0C: rdata <= inten;
                    5'h0D: rdata <= mask;
                    5'h0E: rdata <= edges;
                    5'h0F: rdata <= pol;
                    5'h10: rdata <= raw & ~mask;
                    5'h11: rdata <= raw;
                    5'h12: rdata <= deb;
                    5'h14: rdata <= val;
                    default: rdata <= 32'd0;
                endcase
                if (we) case (addr[6:2])
                    5'h00: gpio_out <= wdata;
                    5'h01: gpio_oe  <= wdata;
                    5'h0C: inten <= wdata;
                    5'h0D: mask  <= wdata;
                    5'h0E: edges <= wdata;
                    5'h0F: pol   <= wdata;
                    5'h12: deb   <= wdata;
                    default: ;
                endcase
            end
        end
    end
endmodule

`default_nettype wire
