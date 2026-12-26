// Aurora G1-5G baseband slot: where the licensed 5G RedCap baseband plugs in.
//
// Like the GPU slot, this fixes the software and hardware contract now and leaves the
// core itself out. No licensed code is in this repository, so PRESENT reads 0 and the mailbox loops
// messages back, which lets the host driver be written and tested before the IP arrives.
//
//   0x00 ID       "BBS0" (0x30534242)
//   0x04 STATUS   [0] PRESENT  [1] power good  [2] running (power, clock on, reset off, not isolated)
//   0x08 PWR      [0] power request  [1] clock enable  [2] reset release  [3] isolation on
//   0x0C SCRATCH
//   0x10 TX       write: push a message to the baseband (dropped when full)
//   0x14 LEVELS   [3:0] messages waiting to go  [11:8] messages waiting for the host
//   0x18 RX       read: next message from the baseband (0 when empty)
//
// Interrupt: at least one message is waiting for the host.
`default_nettype none

module g1_baseband_slot (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        req,            // one-clock access strobe
    input  wire [4:0]  addr,
    input  wire        we,
    input  wire [31:0] wdata,
    output reg  [31:0] rdata,          // valid one clock after req
    output wire        irq,
    // to the power controller, and to the baseband when it is present
    output wire        bb_pwr_req,
    input  wire        bb_pwr_good,
    output wire        bb_clk_en,
    output wire        bb_rst_n,
    output wire        bb_iso
);
    reg [3:0]  pwr;
    reg [31:0] scratch;
    assign bb_pwr_req = pwr[0];
    assign bb_clk_en  = pwr[1];
    assign bb_rst_n   = pwr[2];
    assign bb_iso     = pwr[3];
    wire running = bb_pwr_good && pwr[1] && pwr[2] && !pwr[3];

    // two 8-entry message queues, host -> baseband and baseband -> host
    reg [31:0] txq [0:7];
    reg [31:0] rxq [0:7];
    reg [3:0]  tx_wp, tx_rp, rx_wp, rx_rp;
    wire [3:0] tx_n = tx_wp - tx_rp;
    wire [3:0] rx_n = rx_wp - rx_rp;
    assign irq = (rx_n != 4'd0);
    // no baseband in this build: its side of the queues is a loopback
    wire move = running && (tx_n != 4'd0) && (rx_n != 4'd8);

    always @(posedge clk) begin
        if (!rst_n) begin
            pwr <= 4'b1000; scratch <= 32'd0; rdata <= 32'd0;
            tx_wp <= 4'd0; tx_rp <= 4'd0; rx_wp <= 4'd0; rx_rp <= 4'd0;
        end else begin
            if (move) begin
                rxq[rx_wp[2:0]] <= txq[tx_rp[2:0]];
                tx_rp <= tx_rp + 4'd1; rx_wp <= rx_wp + 4'd1;
            end
            if (req) begin
                case (addr[4:2])
                    3'd0: rdata <= 32'h3053_4242;
                    3'd1: rdata <= {29'd0, running, bb_pwr_good, 1'b0};
                    3'd2: rdata <= {28'd0, pwr};
                    3'd3: rdata <= scratch;
                    3'd5: rdata <= {20'd0, rx_n, 4'd0, tx_n};
                    3'd6: rdata <= (rx_n != 4'd0) ? rxq[rx_rp[2:0]] : 32'd0;
                    default: rdata <= 32'd0;
                endcase
                if (we) case (addr[4:2])
                    3'd2: pwr <= wdata[3:0];
                    3'd3: scratch <= wdata;
                    3'd4: if (tx_n != 4'd8) begin txq[tx_wp[2:0]] <= wdata; tx_wp <= tx_wp + 4'd1; end
                    default: ;
                endcase
                else if (addr[4:2] == 3'd6 && rx_n != 4'd0) rx_rp <= rx_rp + 4'd1;
            end
        end
    end
endmodule

`default_nettype wire
