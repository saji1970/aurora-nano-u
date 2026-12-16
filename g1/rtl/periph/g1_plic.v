// Aurora G1 platform-level interrupt controller (RISC-V PLIC, SiFive layout,
// Linux "riscv,plic0"). One context: hart 0 machine mode (MEIP).
//   0x000000 + 4*i   priority of source i (1..NSRC-1), 3 bits
//   0x001000         pending bits (read only)
//   0x002000         enable bits, context 0
//   0x200000         priority threshold, context 0
//   0x200004         claim (read) / complete (write), context 0
// Sources are level-triggered: a source becomes pending while its line is
// high and it is not being serviced (claimed and not yet completed).
`default_nettype none

module g1_plic #(
    parameter NSRC = 32           // source 0 is reserved ("no interrupt")
) (
    input  wire            clk,
    input  wire            rst_n,
    input  wire            req,
    input  wire [31:0]     addr,
    input  wire            we,
    input  wire [3:0]      be,
    input  wire [31:0]     wdata,
    output reg             ack,
    output reg  [31:0]     rdata,
    input  wire [NSRC-1:0] src,
    output wire            irq          // to the core's MEIP
);
    reg [2:0]      prio [0:NSRC-1];
    reg [NSRC-1:0] pending, enable, active;
    reg [2:0]      threshold;

    // highest-priority enabled pending source (lowest id wins a tie)
    reg [4:0] best_id;
    reg [2:0] best_p;
    integer i;
    always @(*) begin
        best_id = 5'd0; best_p = 3'd0;
        for (i = NSRC - 1; i >= 1; i = i - 1)
            if (pending[i] && enable[i] && prio[i] >= best_p && prio[i] != 3'd0) begin
                best_id = i[4:0]; best_p = prio[i];
            end
    end
    assign irq = (best_id != 5'd0) && (best_p > threshold);

    wire        acc   = req && !ack;
    wire [21:0] off   = addr[21:0];
    wire        is_claim = (off == 22'h200004);

    always @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= 32'd0; pending <= 0; enable <= 0; active <= 0; threshold <= 3'd0;
            for (i = 0; i < NSRC; i = i + 1) prio[i] <= 3'd0;
        end else begin
            ack <= acc;
            // gateways
            pending <= (pending | (src & ~active)) & ~{{(NSRC-1){1'b0}}, 1'b1};
            if (acc) begin
                rdata <= 32'd0;
                if (off < 22'h001000)       rdata <= {29'd0, prio[off[6:2]]};
                else if (off == 22'h001000) rdata <= pending;
                else if (off == 22'h002000) rdata <= enable;
                else if (off == 22'h200000) rdata <= {29'd0, threshold};
                else if (is_claim && !we) begin
                    rdata <= {27'd0, best_id};
                    if (best_id != 5'd0) begin
                        pending[best_id] <= 1'b0;
                        active[best_id]  <= 1'b1;
                    end
                end
                if (we) begin
                    if (off < 22'h001000 && off[6:2] != 5'd0) prio[off[6:2]] <= wdata[2:0];
                    else if (off == 22'h002000) enable <= wdata & ~32'd1;
                    else if (off == 22'h200000) threshold <= wdata[2:0];
                    else if (is_claim)          active[wdata[4:0]] <= 1'b0;
                end
            end
        end
    end
endmodule

`default_nettype wire
