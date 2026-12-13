// Aurora G1 core-local interruptor, SiFive CLINT compatible register layout
// (Linux driver "riscv,clint0"):
//   0x0000 msip       bit0 = machine software interrupt
//   0x4000 mtimecmp   low,  0x4004 high
//   0xBFF8 mtime      low,  0xBFFC high
// mtime advances once every TICK_DIV clocks (50 MHz / 50 = 1 MHz timebase).
`default_nettype none

module g1_clint #(
    parameter TICK_DIV = 50
) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        req,
    input  wire [31:0] addr,
    input  wire        we,
    input  wire [3:0]  be,
    input  wire [31:0] wdata,
    output reg         ack,
    output reg  [31:0] rdata,
    output wire        irq_timer,
    output wire        irq_soft,
    output wire [63:0] mtime_o
);
    reg [63:0] mtime, mtimecmp;
    reg        msip;
    reg [15:0] div;

    assign irq_timer = (mtime >= mtimecmp);
    assign irq_soft  = msip;
    assign mtime_o   = mtime;

    wire [15:0] off = addr[15:0];

    function [31:0] merge(input [31:0] old, input [31:0] nw, input [3:0] b);
        merge = {b[3] ? nw[31:24] : old[31:24], b[2] ? nw[23:16] : old[23:16],
                 b[1] ? nw[15:8]  : old[15:8],  b[0] ? nw[7:0]   : old[7:0]};
    endfunction

    always @(posedge clk) begin
        if (!rst_n) begin
            mtime <= 64'd0; mtimecmp <= 64'hFFFF_FFFF_FFFF_FFFF; msip <= 1'b0; div <= 16'd0;
            ack <= 1'b0; rdata <= 32'd0;
        end else begin
            if (div == TICK_DIV - 1) begin div <= 16'd0; mtime <= mtime + 64'd1; end
            else div <= div + 16'd1;

            ack <= req && !ack;
            if (req && !ack) begin
                case ({off[15:2], 2'b00})
                    16'h0000: rdata <= {31'd0, msip};
                    16'h4000: rdata <= mtimecmp[31:0];
                    16'h4004: rdata <= mtimecmp[63:32];
                    16'hBFF8: rdata <= mtime[31:0];
                    16'hBFFC: rdata <= mtime[63:32];
                    default:  rdata <= 32'd0;
                endcase
                if (we) begin
                    case ({off[15:2], 2'b00})
                        16'h0000: if (be[0]) msip <= wdata[0];
                        16'h4000: mtimecmp[31:0]  <= merge(mtimecmp[31:0],  wdata, be);
                        16'h4004: mtimecmp[63:32] <= merge(mtimecmp[63:32], wdata, be);
                        16'hBFF8: mtime[31:0]     <= merge(mtime[31:0],     wdata, be);
                        16'hBFFC: mtime[63:32]    <= merge(mtime[63:32],    wdata, be);
                        default: ;
                    endcase
                end
            end
        end
    end
endmodule

`default_nettype wire
