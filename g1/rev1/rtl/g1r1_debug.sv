// Aurora G1 rev 1: debug port. A standard RISC-V debug module (riscv-dbg, PULP
// platform, Solderpad 0.51) behind five JTAG pins: OpenOCD and GDB can stop the CPU,
// read and write registers and memory, set breakpoints, step, and load programs.
//
// The CPU runs the debug module's own small program from 0x0000_0000 to 0x0000_0FFF
// while it is stopped; that range is one device on the device bus. There is no separate
// path from the debug port to memory: memory is read and written by the stopped CPU.
//
// Whoever reaches these pins controls the chip. A product needs a lock here.
`default_nettype none

module g1r1_debug (
    input  wire         clk,
    input  wire         rst_n,                // the pin, so that debugging survives a reboot
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [3:0]  be,
    input  wire  [31:0] wdata,
    output logic        ack,
    output wire  [31:0] rdata,
    output wire         halt,                 // to the CPU: stop
    output wire         sys_reset,            // the debugger resets the rest of the chip
    input  wire         tck,
    input  wire         tms,
    input  wire         tdi,
    input  wire         trst_n,
    output wire         tdo,
    output wire         tdo_oe
);
    dm::dmi_req_t  dmi_req;
    dm::dmi_resp_t dmi_resp;
    logic          dmi_rst_n, req_valid, req_ready, resp_valid, resp_ready;
    dmi_jtag #(.IdcodeValue(32'h0A61_0001)) u_jtag (    // not a registered maker's number
        .clk_i(clk), .rst_ni(rst_n), .testmode_i(1'b0),
        .dmi_rst_no(dmi_rst_n), .dmi_req_o(dmi_req), .dmi_req_valid_o(req_valid), .dmi_req_ready_i(req_ready),
        .dmi_resp_i(dmi_resp), .dmi_resp_ready_o(resp_ready), .dmi_resp_valid_i(resp_valid),
        .tck_i(tck), .tms_i(tms), .trst_ni(trst_n), .td_i(tdi), .td_o(tdo), .tdo_oe_o(tdo_oe));

    // 32-bit device bus to the module's 64-bit side; the answer comes one clock later
    wire         acc = req && !ack;
    logic        half;
    wire  [63:0] q;
    always_ff @(posedge clk) begin
        ack <= rst_n && acc;
        if (acc) half <= addr[2];
    end
    assign rdata = half ? q[63:32] : q[31:0];

    localparam dm::hartinfo_t Hart = '{zero1: '0, nscratch: 4'd2, zero0: '0, dataaccess: 1'b1, datasize: dm::DataCount, dataaddr: dm::DataAddr};
    logic mreq, mreq_d;
    always_ff @(posedge clk) mreq_d <= rst_n && mreq;
    dm_top #(.NrHarts(1), .BusWidth(64), .DmBaseAddress(0)) u_dm (
        .clk_i(clk), .rst_ni(rst_n), .next_dm_addr_i('0), .testmode_i(1'b0),
        .ndmreset_o(sys_reset), .ndmreset_ack_i(1'b0), .dmactive_o(), .debug_req_o(halt), .unavailable_i(1'b0), .hartinfo_i(Hart),
        .slave_req_i(acc), .slave_we_i(we), .slave_addr_i({52'd0, addr[11:3], 3'd0}), .slave_be_i(addr[2] ? {be, 4'd0} : {4'd0, be}),
        .slave_wdata_i({2{wdata}}), .slave_rdata_o(q),
        // direct memory access by the debugger is answered with an error
        .master_req_o(mreq), .master_add_o(), .master_we_o(), .master_wdata_o(), .master_be_o(),
        .master_gnt_i(1'b1), .master_r_valid_i(mreq_d), .master_r_err_i(1'b1), .master_r_other_err_i(1'b0), .master_r_rdata_i('0),
        .dmi_rst_ni(dmi_rst_n), .dmi_req_valid_i(req_valid), .dmi_req_ready_o(req_ready), .dmi_req_i(dmi_req),
        .dmi_resp_valid_o(resp_valid), .dmi_resp_ready_i(resp_ready), .dmi_resp_o(dmi_resp));
endmodule

`default_nettype wire
