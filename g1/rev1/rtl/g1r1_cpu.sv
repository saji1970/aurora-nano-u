// Aurora G1 rev 1: the application CPU (one CVA6 RV64GC core with Sv39 MMU and
// L1 caches) with its AXI4 port as plain wires. Everything Aurora-specific
// about the core lives in g1r1_cva6_config_pkg.sv; the core RTL is unmodified
// upstream CVA6, fetched at a pinned commit by scripts/fetch_cva6.sh.
`include "rvfi_types.svh"
`include "cvxif_types.svh"
`include "axi_types.svh"

module g1r1_cpu #(
    parameter logic [63:0] RESET_PC = 64'h0001_0000,
    parameter logic [63:0] HART_ID  = 64'd0
) (
    input  logic        clk,
    input  logic        rst_n,
    input  logic        irq_m_ext,
    input  logic        irq_s_ext,
    input  logic        irq_soft,
    input  logic        irq_timer,
    input  logic        debug_req,

    output logic        awvalid,
    input  logic        awready,
    output logic [4:0]  awid,
    output logic [63:0] awaddr,
    output logic [7:0]  awlen,
    output logic [2:0]  awsize,
    output logic        awlock,
    output logic [5:0]  awatop,
    output logic        wvalid,
    input  logic        wready,
    output logic [63:0] wdata,
    output logic [7:0]  wstrb,
    output logic        wlast,
    input  logic        bvalid,
    output logic        bready,
    input  logic [4:0]  bid,
    input  logic [1:0]  bresp,
    output logic        arvalid,
    input  logic        arready,
    output logic [4:0]  arid,
    output logic [63:0] araddr,
    output logic [7:0]  arlen,
    output logic [2:0]  arsize,
    output logic        arlock,
    input  logic        rvalid,
    output logic        rready,
    input  logic [4:0]  rid,
    input  logic [63:0] rdata,
    input  logic [1:0]  rresp,
    input  logic        rlast
);
    localparam config_pkg::cva6_cfg_t Cfg = build_config_pkg::build_config(cva6_config_pkg::cva6_cfg);

    localparam type axi_ar_chan_t = `AXI_AR_CHAN_T(Cfg);
    localparam type axi_aw_chan_t = `AXI_AW_CHAN_T(Cfg);
    localparam type axi_w_chan_t  = `AXI_W_CHAN_T(Cfg);
    localparam type axi_b_chan_t  = `AXI_B_CHAN_T(Cfg);
    localparam type axi_r_chan_t  = `AXI_R_CHAN_T(Cfg);
    localparam type noc_req_t     = `AXI_REQ_T(Cfg);
    localparam type noc_resp_t    = `AXI_RSP_T(Cfg);

    // Trace probes are not used, but the core needs a real type for them.
    localparam type rvfi_probes_instr_t = `RVFI_PROBES_INSTR_T(Cfg);
    localparam type rvfi_probes_csr_t   = `RVFI_PROBES_CSR_T(Cfg);
    localparam type rvfi_probes_t = struct packed {
        rvfi_probes_csr_t   csr;
        rvfi_probes_instr_t instr;
    };

    noc_req_t  req;
    noc_resp_t rsp;

    cva6_top #(
        .CVA6Cfg    (Cfg),
        .rvfi_probes_t (rvfi_probes_t),
        .noc_req_t  (noc_req_t),
        .noc_resp_t (noc_resp_t)
    ) u_cva6 (
        .clk_i         (clk),
        .rst_ni        (rst_n),
        .boot_addr_i   (RESET_PC),
        .hart_id_i     (HART_ID),
        .irq_i         ({irq_s_ext, irq_m_ext}),
        .ipi_i         (irq_soft),
        .time_irq_i    (irq_timer),
        .debug_req_i   (debug_req),
        .rvfi_probes_o (),
        .cvxif_req_o   (),
        .cvxif_resp_i  ('0),
        .noc_req_o     (req),
        .noc_resp_i    (rsp),
        .dcls_alarm_o  ()
    );

    assign awvalid = req.aw_valid;
    assign awid    = req.aw.id;
    assign awaddr  = req.aw.addr;
    assign awlen   = req.aw.len;
    assign awsize  = req.aw.size;
    assign awlock  = req.aw.lock;
    assign awatop  = req.aw.atop;
    assign wvalid  = req.w_valid;
    assign wdata   = req.w.data;
    assign wstrb   = req.w.strb;
    assign wlast   = req.w.last;
    assign bready  = req.b_ready;
    assign arvalid = req.ar_valid;
    assign arid    = req.ar.id;
    assign araddr  = req.ar.addr;
    assign arlen   = req.ar.len;
    assign arsize  = req.ar.size;
    assign arlock  = req.ar.lock;
    assign rready  = req.r_ready;

    always_comb begin
        rsp          = '0;
        rsp.aw_ready = awready;
        rsp.w_ready  = wready;
        rsp.ar_ready = arready;
        rsp.b_valid  = bvalid;
        rsp.b.id     = bid;
        rsp.b.resp   = bresp;
        rsp.r_valid  = rvalid;
        rsp.r.id     = rid;
        rsp.r.data   = rdata;
        rsp.r.resp   = rresp;
        rsp.r.last   = rlast;
    end
endmodule
