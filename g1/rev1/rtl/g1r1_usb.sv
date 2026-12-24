// Aurora G1 rev 1: USB host port for the 5G modem's data link.
//
// The controller is SpinalHDL's OHCI host (MIT licence, fetched by
// scripts/fetch_usb.sh), so the stock Linux "generic-ohci" driver runs it. It
// is USB 1.1: 12 Mbit/s full speed, which USB 2.0 modems fall back to. This
// file is the glue: device-bus registers, and a 32-bit DMA master on the
// 64-bit memory arbiter.
//
// usb_clk is 48 MHz and unrelated to clk; the controller crosses between them.
`default_nettype none

module g1r1_usb (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         usb_clk,

    // registers, OHCI 1.0a layout
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [3:0]  be,
    input  wire  [31:0] wdata,
    output wire         ack,
    output wire  [31:0] rdata,
    output wire         irq,

    // DMA, see g1r1_mem_arb.sv for the protocol
    output wire         m_req,
    output wire  [31:0] m_addr,
    output wire         m_we,
    output wire  [7:0]  m_be,
    output wire  [63:0] m_wdata,
    input  wire         m_gnt,
    input  wire         m_rvalid,
    input  wire  [63:0] m_rdata,

    // USB pins, before the pads
    input  wire         usb_dp_i,
    output wire         usb_dp_o,
    output wire         usb_dp_oe,
    input  wire         usb_dm_i,
    output wire         usb_dm_o,
    output wire         usb_dm_oe
);
    // release the reset in step with each clock
    logic [1:0] usb_rst;
    always_ff @(posedge usb_clk or negedge rst_n)
        if (!rst_n) usb_rst <= 2'b11;
        else        usb_rst <= {usb_rst[0], 1'b0};

    // One DMA word at a time: a write is done when it is granted, a read when
    // its answer arrives. 12 Mbit/s needs a word every 130 clocks or so.
    wire        stb, wwe;
    wire [29:0] wadr;
    wire [31:0] wdat;
    wire [3:0]  wsel;
    logic       reading;
    always_ff @(posedge clk)
        if (!rst_n)                       reading <= 1'b0;
        else if (m_req && m_gnt && !m_we) reading <= 1'b1;
        else if (m_rvalid)                reading <= 1'b0;

    assign m_req   = stb && !reading;
    assign m_we    = wwe;
    assign m_addr  = {wadr[29:1], 3'b000};
    assign m_be    = wadr[0] ? {wsel, 4'h0} : {4'h0, wsel};
    assign m_wdata = {wdat, wdat};

    UsbOhciWishbone_Dw32_Pc1_Pf48000000 u_ohci (
        .ctrl_clk(clk), .ctrl_reset(!rst_n), .phy_clk(usb_clk), .phy_reset(usb_rst[1]),
        .io_ctrl_CYC(req), .io_ctrl_STB(req), .io_ctrl_ACK(ack), .io_ctrl_WE(we),
        .io_ctrl_ADR(addr[11:2]), .io_ctrl_DAT_MISO(rdata), .io_ctrl_DAT_MOSI(wdata), .io_ctrl_SEL(be),
        .io_dma_CYC(), .io_dma_STB(stb), .io_dma_ACK(wwe ? (m_req && m_gnt) : m_rvalid), .io_dma_WE(wwe),
        .io_dma_ADR(wadr), .io_dma_DAT_MISO(wadr[0] ? m_rdata[63:32] : m_rdata[31:0]), .io_dma_DAT_MOSI(wdat),
        .io_dma_SEL(wsel), .io_dma_ERR(1'b0), .io_dma_CTI(), .io_dma_BTE(),
        .io_interrupt(irq),
        .io_usb_0_dp_read(usb_dp_i), .io_usb_0_dp_write(usb_dp_o), .io_usb_0_dp_writeEnable(usb_dp_oe),
        .io_usb_0_dm_read(usb_dm_i), .io_usb_0_dm_write(usb_dm_o), .io_usb_0_dm_writeEnable(usb_dm_oe));
endmodule

`default_nettype wire
