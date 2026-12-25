// Aurora G1 rev 1: AXI4 (from the CPU) to the two Aurora buses.
//
//   address bit 31 = 1   DRAM: 64-bit pipelined memory port (see g1r1_mem_arb.sv)
//   address bit 31 = 0   devices: the 32-bit G1 device bus of revision 0
//
// One AXI transaction at a time. RISC-V atomics arrive as AXI atomic
// operations (AMO*) and exclusive accesses (LR/SC); both are resolved here,
// so memory and devices never see them. Exclusive accesses use a single
// reservation, which any write to the same doubleword (CPU or DMA) clears.
`default_nettype none

module g1r1_axi_bridge (
    input  wire         clk,
    input  wire         rst_n,

    input  wire         awvalid,
    output logic        awready,
    input  wire  [4:0]  awid,
    input  wire  [63:0] awaddr,
    input  wire  [7:0]  awlen,
    input  wire  [2:0]  awsize,
    input  wire         awlock,
    input  wire  [5:0]  awatop,
    input  wire         wvalid,
    output logic        wready,
    input  wire  [63:0] wdata,
    input  wire  [7:0]  wstrb,
    input  wire         wlast,
    output logic        bvalid,
    input  wire         bready,
    output logic [4:0]  bid,
    output logic [1:0]  bresp,
    input  wire         arvalid,
    output logic        arready,
    input  wire  [4:0]  arid,
    input  wire  [63:0] araddr,
    input  wire  [7:0]  arlen,
    input  wire  [2:0]  arsize,
    input  wire         arlock,
    output logic        rvalid,
    input  wire         rready,
    output logic [4:0]  rid,
    output logic [63:0] rdata,
    output logic [1:0]  rresp,
    output logic        rlast,

    // memory port, one client of g1r1_mem_arb
    output logic        m_req,
    output logic [31:0] m_addr,
    output logic        m_we,
    output logic [7:0]  m_be,
    output logic [63:0] m_wdata,
    input  wire         m_gnt,
    input  wire         m_rvalid,
    input  wire  [63:0] m_rdata,

    // a DMA write was accepted: clear a matching reservation
    input  wire         snoop_we,
    input  wire  [31:0] snoop_addr,

    // device bus
    output logic        d_req,
    output logic [31:0] d_addr,
    output logic        d_we,
    output logic [3:0]  d_be,
    output logic [31:0] d_wdata,
    input  wire         d_ack,
    input  wire  [31:0] d_rdata,
    input  wire         d_err
);
    localparam logic [1:0] OKAY = 2'b00, EXOKAY = 2'b01, SLVERR = 2'b10, DECERR = 2'b11;

    typedef enum logic [3:0] {
        S_IDLE, S_MRD, S_MWR, S_DRD, S_DWDATA, S_DWR, S_BRESP,
        S_ARD, S_ARDW, S_AWR, S_ARESP, S_WDRAIN, S_RERR
    } state_t;
    state_t      st;

    logic [31:0] addr;
    logic [4:0]  id;
    logic [7:0]  beats;        // beats still to issue
    logic [7:0]  rbeats;       // beats still to return
    logic [2:0]  size;
    logic        excl;
    logic [5:0]  atop;
    logic        sc_ok;
    logic        err;
    logic        half;         // device bus: upper word of the doubleword
    logic [63:0] wbuf;
    logic [7:0]  wbe;
    logic [63:0] old;
    logic        prio_wr;      // alternate between read and write when both wait
    logic        b_done, r_done;

    logic        rsv_v;
    logic [28:0] rsv_a;

    // ------------------------------------------------ read return FIFO (memory)
    // The CPU may stall the R channel; at most 8 words are in flight.
    logic [63:0] rf [0:7];
    logic [2:0]  rf_wp, rf_rp;
    logic [3:0]  rf_cnt, inflight;       // stored words; stored + requested words
    wire         rf_pop = (st == S_MRD) && rvalid && rready;
    wire         rf_push = m_rvalid && (st == S_MRD);

    // ------------------------------------------------ atomic ALU
    logic [63:0] amo_new;
    always_comb begin
        automatic logic        w   = (size == 3'd2);
        automatic logic        hi  = addr[2];
        automatic logic [63:0] a, b, r;
        automatic logic        sgn = (atop[2:0] == 3'd4) || (atop[2:0] == 3'd5);   // SMAX, SMIN
        automatic logic        lt;
        a = w ? {{32{sgn & (hi ? old[63] : old[31])}}, (hi ? old[63:32] : old[31:0])} : old;
        b = w ? {{32{sgn & (hi ? wbuf[63] : wbuf[31])}}, (hi ? wbuf[63:32] : wbuf[31:0])} : wbuf;
        lt = sgn ? ($signed(a) < $signed(b)) : (a < b);
        if (atop[5:4] == 2'b11) r = b;                 // SWAP
        else case (atop[2:0])
            3'd0:    r = a + b;                        // ADD
            3'd1:    r = a & ~b;                       // CLR
            3'd2:    r = a ^ b;                        // EOR
            3'd3:    r = a | b;                        // SET
            3'd4:    r = lt ? b : a;                   // SMAX
            3'd5:    r = lt ? a : b;                   // SMIN
            3'd6:    r = lt ? b : a;                   // UMAX
            default: r = lt ? a : b;                   // UMIN
        endcase
        amo_new = w ? {r[31:0], r[31:0]} : r;
    end

    // ------------------------------------------------ outputs
    wire idle    = (st == S_IDLE);
    wire take_wr = idle && awvalid && (prio_wr || !arvalid);
    wire take_rd = idle && arvalid && !take_wr;
    assign awready = take_wr;
    assign arready = take_rd;

    wire room = (inflight < 4'd8) || rf_pop;

    always_comb begin
        m_req = 1'b0; m_we = 1'b0; m_addr = {addr[31:3], 3'b000}; m_be = 8'hFF; m_wdata = wdata;
        wready = 1'b0;
        d_req = 1'b0; d_we = 1'b0; d_addr = {addr[31:3], half, 2'b00}; d_be = 4'hF;
        d_wdata = half ? wbuf[63:32] : wbuf[31:0];
        bvalid = 1'b0; bresp = OKAY; bid = id;
        rvalid = 1'b0; rresp = OKAY; rid = id; rdata = old; rlast = 1'b1;
        case (st)
            S_MRD: begin
                m_req  = (beats != 8'd0) && room;
                rvalid = (rf_cnt != 4'd0);
                rdata  = rf[rf_rp];
                rresp  = excl ? EXOKAY : OKAY;
                rlast  = (rbeats == 8'd1);
            end
            S_MWR: begin
                m_req  = wvalid && !(excl && !sc_ok);
                m_we   = 1'b1;
                m_be   = wstrb;
                wready = (excl && !sc_ok) || m_gnt;
            end
            S_DRD: begin
                d_req = !d_ack;
                // byte lanes of a narrow read, for registers with read side effects
                d_be  = (size == 3'd0) ? 4'b0001 << addr[1:0] :
                        (size == 3'd1) ? 4'b0011 << {addr[1], 1'b0} : 4'hF;
            end
            S_DWDATA: wready = 1'b1;
            S_DWR: begin
                d_req = !d_ack && ((half ? wbe[7:4] : wbe[3:0]) != 4'd0);
                d_we  = 1'b1;
                d_be  = half ? wbe[7:4] : wbe[3:0];
            end
            S_WDRAIN: wready = 1'b1;
            S_BRESP: begin
                bvalid = 1'b1;
                bresp  = err ? SLVERR : (excl && sc_ok) ? EXOKAY : OKAY;
            end
            S_ARD: begin
                m_req  = wvalid;
                wready = m_gnt;
            end
            S_AWR: begin
                m_req = 1'b1; m_we = 1'b1; m_be = wbe; m_wdata = amo_new;
            end
            S_ARESP: begin
                bvalid = !b_done;
                rvalid = !r_done;
                bresp  = err ? SLVERR : OKAY;
                rresp  = err ? SLVERR : OKAY;
            end
            S_RERR: begin
                rvalid = 1'b1;
                rresp  = err ? DECERR : OKAY;
                rlast  = (rbeats == 8'd1);
            end
            default: ;
        endcase
    end

    // ------------------------------------------------ control
    wire [31:0] next_addr = {addr[31:3] + 29'd1, 3'b000};

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            st <= S_IDLE; prio_wr <= 1'b0; rsv_v <= 1'b0; rsv_a <= '0;
            rf_wp <= '0; rf_rp <= '0; rf_cnt <= '0; inflight <= '0;
            addr <= '0; id <= '0; beats <= '0; rbeats <= '0; size <= '0; excl <= 1'b0; atop <= '0;
            sc_ok <= 1'b0; err <= 1'b0; half <= 1'b0; wbuf <= '0; wbe <= '0; old <= '0;
            b_done <= 1'b0; r_done <= 1'b0;
        end else begin
            // read FIFO
            if (rf_push) begin rf[rf_wp] <= m_rdata; rf_wp <= rf_wp + 3'd1; end
            if (rf_pop)  rf_rp <= rf_rp + 3'd1;
            rf_cnt   <= rf_cnt + {3'd0, rf_push} - {3'd0, rf_pop};
            inflight <= inflight + {3'd0, (st == S_MRD) && m_req && m_gnt} - {3'd0, rf_pop};

            case (st)
                S_IDLE: begin
                    err <= 1'b0; b_done <= 1'b0; r_done <= 1'b0;
                    if (take_rd) begin
                        prio_wr <= 1'b1;
                        addr <= araddr[31:0]; id <= arid; size <= arsize; excl <= arlock;
                        beats <= arlen + 8'd1; rbeats <= arlen + 8'd1;
                        half  <= araddr[2] && (arsize != 3'd3);
                        old   <= '0;
                        if (araddr[63:32] != 32'd0) begin err <= 1'b1; st <= S_RERR; end
                        else if (araddr[31]) begin
                            st <= S_MRD;
                            if (arlock) begin rsv_v <= 1'b1; rsv_a <= araddr[31:3]; end
                        end else st <= S_DRD;
                    end else if (take_wr) begin
                        prio_wr <= 1'b0;
                        addr <= awaddr[31:0]; id <= awid; size <= awsize; excl <= awlock; atop <= awatop;
                        beats <= awlen + 8'd1; half <= 1'b0;
                        sc_ok <= rsv_v && (rsv_a == awaddr[31:3]) &&
                                 !(snoop_we && snoop_addr[31:3] == awaddr[31:3]);
                        if (awlock) rsv_v <= 1'b0;
                        if (awaddr[63:32] != 32'd0) begin err <= 1'b1; st <= S_WDRAIN; end
                        else if (awatop[5]) begin
                            // atomics work on DRAM only; on devices they answer with an error
                            if (awaddr[31]) st <= S_ARD;
                            else begin err <= 1'b1; st <= S_WDRAIN; end
                        end else if (awaddr[31]) st <= S_MWR;
                        else st <= S_DWDATA;
                    end
                end

                // ---------------- memory read burst
                S_MRD: begin
                    if (m_req && m_gnt) begin addr <= next_addr; beats <= beats - 8'd1; end
                    if (rf_pop) begin
                        rbeats <= rbeats - 8'd1;
                        if (rbeats == 8'd1) st <= S_IDLE;
                    end
                end

                // ---------------- memory write burst
                S_MWR: if (wvalid && wready) begin
                    if (rsv_v && rsv_a == addr[31:3]) rsv_v <= 1'b0;
                    addr <= next_addr;
                    if (wlast) st <= S_BRESP;
                end

                // ---------------- device read, 32 bits at a time
                S_DRD: if (d_ack) begin
                    if (d_err) err <= 1'b1;
                    if (half) old[63:32] <= d_rdata; else old[31:0] <= d_rdata;
                    if (size == 3'd3 && !half) half <= 1'b1;
                    else begin st <= S_RERR; end
                end
                S_RERR: if (rready) begin
                    rbeats <= rbeats - 8'd1;
                    addr   <= next_addr;
                    half   <= 1'b0;
                    if (rbeats == 8'd1) st <= S_IDLE;
                    else if (!err)      st <= S_DRD;
                end

                // ---------------- device write
                S_DWDATA: if (wvalid) begin
                    wbuf <= wdata; wbe <= wstrb; beats <= {7'd0, wlast}; half <= 1'b0;
                    st <= S_DWR;
                end
                S_DWR: if (d_ack || !((half ? wbe[7:4] : wbe[3:0]) != 4'd0)) begin
                    if (d_ack && d_err) err <= 1'b1;
                    if (!half) half <= 1'b1;
                    else begin
                        half <= 1'b0; addr <= next_addr;
                        st <= beats[0] ? S_BRESP : S_DWDATA;
                    end
                end
                S_WDRAIN: if (wvalid && wlast) st <= atop[5] ? S_ARESP : S_BRESP;
                S_BRESP:  if (bready) st <= S_IDLE;

                // ---------------- atomic read-modify-write
                S_ARD: if (wvalid && m_gnt) begin wbuf <= wdata; wbe <= wstrb; st <= S_ARDW; end
                S_ARDW: if (m_rvalid) begin old <= m_rdata; st <= S_AWR; end
                S_AWR: if (m_gnt) begin
                    if (rsv_v && rsv_a == addr[31:3]) rsv_v <= 1'b0;
                    st <= S_ARESP;
                end
                S_ARESP: begin
                    if (bvalid && bready) b_done <= 1'b1;
                    if (rvalid && rready) r_done <= 1'b1;
                    if ((b_done || bready) && (r_done || rready)) st <= S_IDLE;
                end
                default: st <= S_IDLE;
            endcase

            if (snoop_we && rsv_v && rsv_a == snoop_addr[31:3]) rsv_v <= 1'b0;
        end
    end
endmodule

`default_nettype wire
