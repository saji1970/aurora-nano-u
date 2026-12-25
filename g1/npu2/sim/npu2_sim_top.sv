// Simulation top: the NPU2 on its own, with either rev 1's own RAM controller and
// the pins of the two RAM chips (HYPERRAM=1), or the bare 64-bit port.
`default_nettype none
module npu2_sim_top #(parameter bit HYPERRAM = 1, parameter int RQ = 2) (
    input  wire clk, input wire rst_n, input wire phase,
    input  wire req, input wire [31:0] addr, input wire we, input wire [31:0] wdata, output wire ack, output wire [31:0] rdata, output wire irq,
    output wire p_req, output wire [31:0] p_addr, output wire p_we, output wire [63:0] p_wdata,
    input  wire p_gnt, input wire p_rvalid, input wire [63:0] p_rdata,
    output wire ram_rst_n, output wire [1:0] ram_cs_n, output wire ram_ck, output wire [7:0] ram_dq_o, output wire ram_dq_oe,
    input  wire [7:0] ram_dq_i, output wire ram_rwds_o, output wire ram_rwds_oe, input wire ram_rwds_i
);
    wire m_req, m_we, m_gnt, m_rvalid; wire [31:0] m_addr; wire [7:0] m_be; wire [63:0] m_wdata, m_rdata;
`ifdef GATES
    g1_npu2 u_npu (                          // the synthesized netlist
`else
    g1_npu2 #(.RQ(RQ)) u_npu (
`endif
        .clk, .rst_n, .req, .addr, .we, .wdata, .ack, .rdata, .irq,
        .m_req, .m_addr, .m_we, .m_be, .m_wdata, .m_gnt, .m_rvalid, .m_rdata);
    assign p_addr = m_addr; assign p_we = m_we; assign p_wdata = m_wdata;
    if (HYPERRAM) begin : g_h
        assign p_req = 1'b0;
        g1r1_hyperram u_ram (.clk, .rst_n, .flush(1'b0), .phase, .req(1'b0), .addr(32'd0), .we(1'b0), .wdata(32'd0), .ack(), .rdata(),
            .m_req, .m_addr, .m_we, .m_be, .m_wdata, .m_gnt, .m_rvalid, .m_rdata,
            .ram_rst_n, .ram_cs_n, .ram_ck, .ram_ck_n(), .ram_dq_o, .ram_dq_oe, .ram_dq_i, .ram_rwds_o, .ram_rwds_oe, .ram_rwds_i);
    end else begin : g_p
        assign p_req = m_req; assign m_gnt = p_gnt; assign m_rvalid = p_rvalid; assign m_rdata = p_rdata;
        assign {ram_rst_n, ram_cs_n, ram_ck, ram_dq_o, ram_dq_oe, ram_rwds_o, ram_rwds_oe} = '0;
    end
endmodule
`default_nettype wire
