// Aurora G1 rev 1: memory arbiter. NC clients share one pipelined 64-bit
// memory port; client 0 has the highest priority (display first, because a
// late pixel is visible, the CPU last).
//
// Port protocol, both sides: a request is taken in the cycle where req and gnt
// are high. Reads answer later with rvalid, in request order; a client must be
// able to accept every answer it asked for. Writes have no answer.
//
// An atomic read-modify-write by the CPU is not locked against DMA writes to
// the same doubleword: software never points DMA at a lock.
`default_nettype none

module g1r1_mem_arb #(
    parameter int NC    = 3,
    parameter int DEPTH = 16            // reads in flight, power of two
) (
    input  wire                 clk,
    input  wire                 rst_n,
    input  wire  [NC-1:0]       c_req,
    input  wire  [NC-1:0][31:0] c_addr,
    input  wire  [NC-1:0]       c_we,
    input  wire  [NC-1:0][7:0]  c_be,
    input  wire  [NC-1:0][63:0] c_wdata,
    output logic [NC-1:0]       c_gnt,
    output logic [NC-1:0]       c_rvalid,
    output logic [63:0]         c_rdata,

    output logic                m_req,
    output logic [31:0]         m_addr,
    output logic                m_we,
    output logic [7:0]          m_be,
    output logic [63:0]         m_wdata,
    input  wire                 m_gnt,
    input  wire                 m_rvalid,
    input  wire  [63:0]         m_rdata
);
    localparam int IW = (NC > 1) ? $clog2(NC) : 1;
    localparam int AW = $clog2(DEPTH);

    logic [IW-1:0] who [0:DEPTH-1];
    logic [AW-1:0] wp, rp;
    logic [AW:0]   cnt;
    logic [IW-1:0] sel;
    logic          any;

    always_comb begin
        sel = '0; any = 1'b0;
        for (int i = NC - 1; i >= 0; i--)
            if (c_req[i] && (c_we[i] || cnt != (AW+1)'(DEPTH))) begin sel = IW'(i); any = 1'b1; end
        m_req = any; m_addr = c_addr[sel]; m_we = c_we[sel]; m_be = c_be[sel]; m_wdata = c_wdata[sel];
        c_gnt = '0; c_gnt[sel] = any && m_gnt;
        c_rvalid = '0; c_rvalid[who[rp]] = m_rvalid;
        c_rdata = m_rdata;
    end

    wire push = m_req && m_gnt && !m_we;
    always_ff @(posedge clk) begin
        if (!rst_n) begin wp <= '0; rp <= '0; cnt <= '0; end
        else begin
            if (push)     begin who[wp] <= sel; wp <= wp + 1'b1; end
            if (m_rvalid) rp <= rp + 1'b1;
            cnt <= cnt + (AW+1)'(push) - (AW+1)'(m_rvalid);
        end
    end
endmodule

`default_nettype wire
