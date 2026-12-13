// Aurora G1 local bus decoder: one master, NS slaves.
//
// Every slave sees the master's request lines; only the selected slave gets
// req. Requests to an address no slave claims finish one cycle later with
// bus_err (the core turns that into an access-fault exception).
//
// The application cluster's AXI4 network (see docs) bridges onto this bus
// for the always-on island; in this first SoC the R1 core is the only master.
`default_nettype none

module g1_bus_decoder #(
    parameter NS = 8,
    // per-slave base and mask, packed: slave i uses bits [32*i +: 32]
    parameter [32*NS-1:0] BASE = 0,
    parameter [32*NS-1:0] MASK = 0
) (
    input  wire              clk,
    input  wire              rst_n,
    // master side
    input  wire              m_req,
    input  wire [31:0]       m_addr,
    input  wire              m_we,
    input  wire [3:0]        m_be,
    input  wire [31:0]       m_wdata,
    output reg               m_ack,
    output reg  [31:0]       m_rdata,
    output reg               m_err,
    // slave side
    output wire [NS-1:0]     s_req,
    output wire [31:0]       s_addr,
    output wire              s_we,
    output wire [3:0]        s_be,
    output wire [31:0]       s_wdata,
    input  wire [NS-1:0]     s_ack,
    input  wire [32*NS-1:0]  s_rdata
);
    assign s_addr  = m_addr;
    assign s_we    = m_we;
    assign s_be    = m_be;
    assign s_wdata = m_wdata;

    wire [NS-1:0] hit;
    genvar g;
    generate
        for (g = 0; g < NS; g = g + 1) begin : gdec
            assign hit[g]   = ((m_addr & MASK[32*g +: 32]) == BASE[32*g +: 32]);
            assign s_req[g] = m_req && hit[g];
        end
    endgenerate

    // unmapped access: answer with an error one cycle later
    reg miss_ack;
    always @(posedge clk) begin
        if (!rst_n) miss_ack <= 1'b0;
        else        miss_ack <= m_req && (hit == {NS{1'b0}}) && !miss_ack;
    end

    integer i;
    always @(*) begin
        m_ack   = miss_ack;
        m_err   = miss_ack;
        m_rdata = 32'd0;
        for (i = 0; i < NS; i = i + 1) begin
            if (s_ack[i]) begin
                m_ack   = 1'b1;
                m_rdata = s_rdata[32*i +: 32];
            end
        end
    end
endmodule

`default_nettype wire
