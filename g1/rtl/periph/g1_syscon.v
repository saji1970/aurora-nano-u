// Aurora G1 system controller.
//   0x00 CTRL   write 0x5555 = power off, 0x7777 = reboot (Linux syscon-poweroff
//               / syscon-reboot), 0x3333 = test pass, 0xFAxx = test fail code xx
//   0x04 ID     "AG1\x01" (Aurora G1, rev 1)
//   0x08 GPIO_OUT   0x0C GPIO_IN
`default_nettype none

module g1_syscon (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        req,
    input  wire [31:0] addr,
    input  wire        we,
    input  wire [3:0]  be,
    input  wire [31:0] wdata,
    output reg         ack,
    output reg  [31:0] rdata,
    output reg         poweroff,
    output reg         reboot,
    output reg  [15:0] code,
    output reg  [31:0] gpio_out,
    input  wire [31:0] gpio_in
);
    always @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= 32'd0; poweroff <= 1'b0; reboot <= 1'b0; code <= 16'd0; gpio_out <= 32'd0;
        end else begin
            ack <= req && !ack;
            reboot <= 1'b0;
            if (req && !ack) begin
                case (addr[3:2])
                    2'd0: rdata <= {16'd0, code};
                    2'd1: rdata <= 32'h0147_4741;
                    2'd2: rdata <= gpio_out;
                    default: rdata <= gpio_in;
                endcase
                if (we) begin
                    case (addr[3:2])
                        2'd0: begin
                            code <= wdata[15:0];
                            if (wdata[15:0] == 16'h7777) reboot <= 1'b1;
                            else poweroff <= 1'b1;
                        end
                        2'd2: gpio_out <= wdata;
                        default: ;
                    endcase
                end
            end
        end
    end
endmodule

`default_nettype wire
