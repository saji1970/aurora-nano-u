// Aurora G1 GPU slot (placeholder in this revision).
//
// The GPU plan (docs/aurora-g1-soc-spec.md, "GPU"):
//   * FPGA / simulation proof: Vortex (open RISC-V GPGPU, Georgia Tech,
//     Apache-2.0) behind an AXI4 master port and this control window.
//   * 6 nm silicon: a licensed mobile GPU with Android Vulkan / OpenGL ES
//     drivers (Imagination IMG BXE/DXT or Think Silicon NEMA class) in the
//     same slot: same control window, same AXI master, same interrupt.
//
// This revision only answers the control window so software can probe it:
//   0x00 ID      "GPU0" (0x30555047)
//   0x04 STATUS  bit0 PRESENT = 0 (no GPU core in this build)
//   0x08 SCRATCH read/write, for driver bring-up tests
`default_nettype none

module g1_gpu_slot (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        req,
    input  wire [31:0] addr,
    input  wire        we,
    input  wire [3:0]  be,
    input  wire [31:0] wdata,
    output reg         ack,
    output reg  [31:0] rdata,
    output wire        irq
);
    reg [31:0] scratch;
    assign irq = 1'b0;
    always @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= 32'd0; scratch <= 32'd0;
        end else begin
            ack <= req && !ack;
            if (req && !ack) begin
                case (addr[3:2])
                    2'd0: rdata <= 32'h3055_5047;
                    2'd1: rdata <= 32'd0;
                    2'd2: rdata <= scratch;
                    default: rdata <= 32'd0;
                endcase
                if (we && addr[3:2] == 2'd2) scratch <= wdata;
            end
        end
    end
endmodule

`default_nettype wire
