// The Xilinx 7-series cells of aurora_k7_top.sv, in plain Verilog because the SystemVerilog front end of
// Yosys does not know their parameters.
`default_nettype none
`ifndef CHIP_MHZ                              // a parameter cannot pass from SystemVerilog through Yosys to here
`define CHIP_MHZ 31                           // 24 to 48; the same number as in aurora_k7_top.sv
`endif
module k7_clocks (
    input  wire clk50,
    output wire clk50_g, output wire clk, output wire usb_clk, output wire pclk, output wire bclk, output wire locked
);
    wire fb, fb2, c_sys, c_usb, l1, l2;
    wire c_pix, c_bit, in50;
    IBUF u_in (.I(clk50), .O(in50));
    BUFG u_bi (.I(in50), .O(clk50_g));
    MMCME2_ADV #(
        .BANDWIDTH("OPTIMIZED"), .CLKIN1_PERIOD(20.0), .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(20.125),
        .CLKOUT0_DIVIDE_F(21.0), .CLKOUT1_DIVIDE(40), .CLKOUT2_DIVIDE(8)
    ) u_mmcm (
        .CLKIN1(clk50_g), .CLKIN2(1'b0), .CLKINSEL(1'b1), .CLKFBIN(fb), .CLKFBOUT(fb),
        .CLKOUT0(c_usb), .CLKOUT1(c_pix), .CLKOUT2(c_bit),
        .DADDR(7'd0), .DCLK(1'b0), .DEN(1'b0), .DI(16'd0), .DWE(1'b0),
        .PSCLK(1'b0), .PSEN(1'b0), .PSINCDEC(1'b0), .PWRDWN(1'b0), .RST(1'b0), .LOCKED(l1));
    // the chip's own clock: 50 MHz x CHIP_MHZ / 2 / 25
    MMCME2_ADV #(
        .BANDWIDTH("OPTIMIZED"), .CLKIN1_PERIOD(20.0), .DIVCLK_DIVIDE(1), .CLKFBOUT_MULT_F(`CHIP_MHZ / 2.0), .CLKOUT0_DIVIDE_F(25.0)
    ) u_mmcm2 (
        .CLKIN1(clk50_g), .CLKIN2(1'b0), .CLKINSEL(1'b1), .CLKFBIN(fb2), .CLKFBOUT(fb2), .CLKOUT0(c_sys),
        .DADDR(7'd0), .DCLK(1'b0), .DEN(1'b0), .DI(16'd0), .DWE(1'b0),
        .PSCLK(1'b0), .PSEN(1'b0), .PSINCDEC(1'b0), .PWRDWN(1'b0), .RST(1'b0), .LOCKED(l2));
    assign locked = l1 && l2;
    BUFG u_bu (.I(c_usb), .O(usb_clk));
    BUFG u_bs (.I(c_sys), .O(clk));
    BUFG u_bp (.I(c_pix), .O(pclk));
    BUFG u_bb (.I(c_bit), .O(bclk));
endmodule

// ten bits per pixel clock, lowest first, on a differential pair
module k7_hdmi_out (
    input  wire pclk, input wire bclk, input wire rst, input wire [9:0] d, output wire p, output wire n
);
    wire o, s1, s2;
    OSERDESE2 #(.DATA_RATE_OQ("DDR"), .DATA_RATE_TQ("SDR"), .DATA_WIDTH(10), .SERDES_MODE("MASTER"), .TRISTATE_WIDTH(1)) u_m (
        .CLK(bclk), .CLKDIV(pclk), .D1(d[0]), .D2(d[1]), .D3(d[2]), .D4(d[3]), .D5(d[4]), .D6(d[5]), .D7(d[6]), .D8(d[7]),
        .OCE(1'b1), .RST(rst), .SHIFTIN1(s1), .SHIFTIN2(s2), .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TBYTEIN(1'b0), .TCE(1'b0), .OQ(o));
    OSERDESE2 #(.DATA_RATE_OQ("DDR"), .DATA_RATE_TQ("SDR"), .DATA_WIDTH(10), .SERDES_MODE("SLAVE"), .TRISTATE_WIDTH(1)) u_s (
        .CLK(bclk), .CLKDIV(pclk), .D1(1'b0), .D2(1'b0), .D3(d[8]), .D4(d[9]), .D5(1'b0), .D6(1'b0), .D7(1'b0), .D8(1'b0),
        .OCE(1'b1), .RST(rst), .SHIFTIN1(1'b0), .SHIFTIN2(1'b0), .T1(1'b0), .T2(1'b0), .T3(1'b0), .T4(1'b0), .TBYTEIN(1'b0), .TCE(1'b0), .SHIFTOUT1(s1), .SHIFTOUT2(s2));
    OBUFDS u_o (.I(o), .O(p), .OB(n));
endmodule
`default_nettype wire
