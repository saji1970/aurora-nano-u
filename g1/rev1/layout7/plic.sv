// The interrupt controller of rtl/g1r1_plic.sv with a faster way to find the winner, for the 7 nm trial.
// layout7/same_plic.sh proves that both give the same outputs at every clock.
// Aurora G1 rev 1: platform-level interrupt controller (RISC-V PLIC register
// map, Linux "riscv,plic0" / "sifive,plic-1.0.0") with NCTX contexts.
// Context 0 = hart 0 machine mode, context 1 = hart 0 supervisor mode.
//   0x000000 + 4*i        priority of source i (3 bits)
//   0x001000              pending
//   0x002000 + 0x80*c     enable bits, context c
//   0x200000 + 0x1000*c   threshold; +4 claim (read) / complete (write)
// Sources are level-triggered (same gateway rule as revision 0).
`default_nettype none

module g1r1_plic #(
    parameter int NSRC = 32,          // source 0 is reserved
    parameter int NCTX = 2
) (
    input  wire              clk,
    input  wire              rst_n,
    input  wire              req,
    input  wire  [31:0]      addr,
    input  wire              we,
    input  wire  [31:0]      wdata,
    output logic             ack,
    output logic [31:0]      rdata,
    input  wire  [NSRC-1:0]  src,
    output logic [NCTX-1:0]  irq
);
    logic [2:0]      prio   [0:NSRC-1];
    logic [NSRC-1:0] enable [0:NCTX-1];
    logic [2:0]      thr    [0:NCTX-1];
    logic [NSRC-1:0] pending, active;
    logic [4:0]      best   [0:NCTX-1];

    // highest priority wins, lowest id on a tie; the threshold masks irq only.
    // Winners of pairs, then of pairs of winners: 5 steps, where the original compares all 31 sources in a row
    localparam int N2 = 1 << $clog2(NSRC);
    always_comb begin
        for (int c = 0; c < NCTX; c++) begin
            automatic logic [2:0] bp [0:2*N2-1];
            automatic logic [4:0] bi [0:2*N2-1];
            bp[0] = 3'd0; bi[0] = 5'd0;
            for (int i = 0; i < N2; i++) begin
                bp[N2+i] = (i > 0 && i < NSRC && pending[i] && enable[c][i]) ? prio[i] : 3'd0;
                bi[N2+i] = (bp[N2+i] != 3'd0) ? 5'(i) : 5'd0;
            end
            for (int k = N2 - 1; k >= 1; k--) begin
                bp[k] = (bp[2*k] >= bp[2*k+1]) ? bp[2*k] : bp[2*k+1];
                bi[k] = (bp[2*k] >= bp[2*k+1]) ? bi[2*k] : bi[2*k+1];
            end
            best[c] = bi[1];
            irq[c]  = (bi[1] != 5'd0) && (bp[1] > thr[c]);
        end
    end

    wire         acc      = req && !ack;
    wire  [25:0] off      = addr[25:0];
    wire         in_prio  = (off < 26'h001000);
    wire         in_pend  = (off == 26'h001000);
    wire         in_en    = (off[25:12] == 14'h002) && (off[6:0] == 7'd0) && (off[11:7] < 5'(NCTX));
    wire         in_ctx   = (off[25:21] == 5'd1) && (off[20:12] < 9'(NCTX));
    wire  [$clog2(NCTX)-1:0] ec = off[7 +: $clog2(NCTX)];
    wire  [$clog2(NCTX)-1:0] cc = off[12 +: $clog2(NCTX)];
    wire         in_thr   = in_ctx && (off[11:0] == 12'h000);
    wire         in_claim = in_ctx && (off[11:0] == 12'h004);

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= '0; pending <= '0; active <= '0;
            for (int i = 0; i < NSRC; i++) prio[i] <= '0;
            for (int c = 0; c < NCTX; c++) begin enable[c] <= '0; thr[c] <= '0; end
        end else begin
            ack     <= acc;
            pending <= (pending | (src & ~active)) & ~NSRC'(1);
            if (acc) begin
                rdata <= in_prio  ? {29'd0, prio[off[6:2]]} :
                         in_pend  ? pending :
                         in_en    ? enable[ec] :
                         in_thr   ? {29'd0, thr[cc]} :
                         in_claim ? {27'd0, best[cc]} : 32'd0;
                if (in_claim && !we && best[cc] != 5'd0) begin
                    pending[best[cc]] <= 1'b0;
                    active[best[cc]]  <= 1'b1;
                end
                if (we) begin
                    if (in_prio && off[11:7] == 5'd0 && off[6:2] != 5'd0) prio[off[6:2]] <= wdata[2:0];
                    if (in_en)    enable[ec] <= wdata & ~32'd1;
                    if (in_thr)   thr[cc]    <= wdata[2:0];
                    if (in_claim) active[wdata[4:0]] <= 1'b0;
                end
            end
        end
    end
endmodule

`default_nettype wire
