// The eye chip with its pins. One clock of 48 MHz, no PLL. Everything from outside is synchronised where it enters.
// `cam_sda` and `cam_scl` are pulled low or left alone; `spi_miso` is off while the chip is not selected.
`default_nettype none
module g1e_chip #(parameter int HOLD = 24, parameter int SETTLE = 14, parameter int RST = 16) (
    input  wire       clk, input wire reset_n,
    // the processor: control and answers
    input  wire       spi_sck, input wire spi_cs_n, input wire spi_mosi, output wire spi_miso, output wire spi_miso_oe, output wire irq,
    // the camera
    output logic      cam_mclk, input wire cam_pclk, input wire cam_vsync, input wire cam_href, input wire [7:0] cam_d,
    output wire       cam_scl_low, output wire cam_sda_low, input wire cam_sda,
    // the processor: photos, like a camera
    output wire       pic_pclk, output wire pic_vsync, output wire pic_href, output wire [7:0] pic_d,
    // the person who wears it, and the people in front
    input  wire       allow_switch, output wire lamp, input wire lamp_sense
);
    wire rst_n;
    g1e_reset #(.BITS(RST)) u_rst (.clk, .pin_n(reset_n), .rst_n);
    wire [255:0] fuses;
    g1e_fuses u_fuses (.hash(fuses));
    wire req, we, ack; wire [6:0] idx; wire [31:0] wdata, rdata;
    g1e_spi u_spi (.clk, .rst_n, .sck(spi_sck), .cs_n(spi_cs_n), .mosi(spi_mosi), .miso(spi_miso), .miso_oe(spi_miso_oe), .req, .we, .idx, .wdata, .ack, .rdata);
    logic [1:0] key;
    always_ff @(posedge clk) begin key <= rst_n ? {key[0], allow_switch} : 2'b00; cam_mclk <= rst_n && !cam_mclk; end
    g1e_core #(.HOLD(HOLD), .SETTLE(SETTLE)) u_core (.clk, .rst_n, .req, .we, .idx, .wdata, .ack, .rdata, .irq, .fuses, .allow_key(key[1]), .lamp, .lamp_sense,
        .c_pclk(cam_pclk), .c_vsync(cam_vsync), .c_href(cam_href), .c_d(cam_d), .scl_low(cam_scl_low), .sda_low(cam_sda_low), .sda(cam_sda),
        .o_pclk(pic_pclk), .o_vsync(pic_vsync), .o_href(pic_href), .o_d(pic_d));
endmodule
`default_nettype wire
