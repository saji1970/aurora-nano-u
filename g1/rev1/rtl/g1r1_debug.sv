// Aurora G1 rev 1: debug port. A standard RISC-V debug module (riscv-dbg, PULP
// platform, Solderpad 0.51) behind five JTAG pins: OpenOCD and GDB can stop the CPU,
// read and write registers and memory, set breakpoints, step, and load programs.
//
// The CPU runs the debug module's own small program from 0x0000_0000 to 0x0000_0FFF
// while it is stopped; that range is one device on the device bus. There is no separate
// path from the debug port to memory: memory is read and written by the stopped CPU.
//
// Whoever reaches these pins controls the chip, so there is a lock (`open`, from
// g1r1_secure.sv). While it is closed the debugger can only read the chip's identity:
// every access to the debug module is answered with an error, and nothing reaches the CPU.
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
    input  wire         open,                 // the lock is open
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
    dm::dmi_resp_t dm_resp;
    logic          dmi_rst_n, req_valid, req_ready, resp_valid, resp_ready, dm_ready, dm_valid, refused;
    wire           dm_halt, dm_reset;
    always_ff @(posedge clk)
        if (!rst_n) refused <= 1'b0;
        else if (refused) refused <= !resp_ready;
        else refused <= req_valid && !open;
    assign req_ready  = !refused && (dm_ready || !open);
    assign resp_valid = refused || dm_valid;
    assign dmi_resp   = refused ? '{data: '0, resp: dm::DTM_ERR} : dm_resp;
    assign halt       = dm_halt && open;
    assign sys_reset  = dm_reset && open;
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
        .ndmreset_o(dm_reset), .ndmreset_ack_i(1'b0), .dmactive_o(), .debug_req_o(dm_halt), .unavailable_i(1'b0), .hartinfo_i(Hart),
        .slave_req_i(acc), .slave_we_i(we), .slave_addr_i({52'd0, addr[11:3], 3'd0}), .slave_be_i(addr[2] ? {be, 4'd0} : {4'd0, be}),
        .slave_wdata_i({2{wdata}}), .slave_rdata_o(q),
        // direct memory access by the debugger is answered with an error
        .master_req_o(mreq), .master_add_o(), .master_we_o(), .master_wdata_o(), .master_be_o(),
        .master_gnt_i(1'b1), .master_r_valid_i(mreq_d), .master_r_err_i(1'b1), .master_r_other_err_i(1'b0), .master_r_rdata_i('0),
        .dmi_rst_ni(dmi_rst_n), .dmi_req_valid_i(req_valid && open && !refused), .dmi_req_ready_o(dm_ready), .dmi_req_i(dmi_req),
        .dmi_resp_valid_o(dm_valid), .dmi_resp_ready_i(resp_ready && !refused), .dmi_resp_o(dm_resp));
endmodule

`default_nettype wire
