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

    // The controller asks for one 32-bit word at a time and waits for it, which
    // would cost half the speed of the line with a RAM that is only fast in
    // bursts. So a read fetches from its address up to the end of the 64-byte
    // block, and the words that follow are ready. Order matters to the software
    // that shares lists with the controller: the fetch goes upwards from the word
    // asked for, and what it brought is forgotten at a write or after 128 clocks.
    wire        stb, wwe;
    wire [29:0] wadr;
    wire [31:0] wdat;
    wire [3:0]  wsel;
    logic [63:0] buf_d [0:7];
    logic [7:0]  valid;
    logic [25:0] tag;
    logic [2:0]  ask, got;                    // next word to ask for, to receive
    logic        asking, waiting;             // requests left; answers left
    logic [6:0]  age;
    logic        stale;

    wire         mine = (tag == wadr[29:4]) && !stale;
    wire         hit  = stb && !wwe && mine && valid[wadr[3:1]];
    wire         miss = stb && !wwe && !hit && !waiting;
    wire         wgo  = stb && wwe && !asking;
    wire [63:0]  word = buf_d[wadr[3:1]];

    assign m_req   = asking || wgo;
    assign m_we    = !asking;
    assign m_addr  = asking ? {tag, ask, 3'b000} : {wadr[29:1], 3'b000};
    assign m_be    = asking ? 8'hFF : wadr[0] ? {wsel, 4'h0} : {4'h0, wsel};
    assign m_wdata = {wdat, wdat};
    wire         wdone = wgo && m_gnt;

    always_ff @(posedge clk) begin
        if (m_rvalid) buf_d[got] <= m_rdata;
        if (!rst_n) begin
            valid <= '0; tag <= '0; ask <= '0; got <= '0; asking <= 1'b0; waiting <= 1'b0; age <= '0; stale <= 1'b1;
        end else begin
            if (valid == '0) age <= '0;       // counts from the first answer
            else if (age != '1) age <= age + 7'd1; else stale <= 1'b1;
            if (wdone) stale <= 1'b1;
            if (asking && m_gnt) begin ask <= ask + 3'd1; if (ask == 3'd7) asking <= 1'b0; end
            if (m_rvalid) begin valid[got] <= 1'b1; got <= got + 3'd1; if (got == 3'd7) waiting <= 1'b0; end
            if (miss) begin
                tag <= wadr[29:4]; ask <= wadr[3:1]; got <= wadr[3:1]; valid <= '0;
                asking <= 1'b1; waiting <= 1'b1; age <= '0; stale <= 1'b0;
            end
        end
    end

    UsbOhciWishbone_Dw32_Pc1_Pf48000000 u_ohci (
        .ctrl_clk(clk), .ctrl_reset(!rst_n), .phy_clk(usb_clk), .phy_reset(usb_rst[1]),
        .io_ctrl_CYC(req), .io_ctrl_STB(req), .io_ctrl_ACK(ack), .io_ctrl_WE(we),
        .io_ctrl_ADR(addr[11:2]), .io_ctrl_DAT_MISO(rdata), .io_ctrl_DAT_MOSI(wdata), .io_ctrl_SEL(be),
        .io_dma_CYC(), .io_dma_STB(stb), .io_dma_ACK(wwe ? wdone : hit), .io_dma_WE(wwe),
        .io_dma_ADR(wadr), .io_dma_DAT_MISO(wadr[0] ? word[63:32] : word[31:0]), .io_dma_DAT_MOSI(wdat),
        .io_dma_SEL(wsel), .io_dma_ERR(1'b0), .io_dma_CTI(), .io_dma_BTE(),
        .io_interrupt(irq),
        .io_usb_0_dp_read(usb_dp_i), .io_usb_0_dp_write(usb_dp_o), .io_usb_0_dp_writeEnable(usb_dp_oe),
        .io_usb_0_dm_read(usb_dm_i), .io_usb_0_dm_write(usb_dm_o), .io_usb_0_dm_writeEnable(usb_dm_oe));
endmodule

`default_nettype wire
