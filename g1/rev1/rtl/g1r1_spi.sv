// Aurora G1 rev 1: SPI master with the register map of the SiFive SPI, so the
// stock Linux driver (spi-sifive) runs it. Used twice: SD card and scanner. Single data
// line, 8-bit words, one chip select.
//   0x00 sckdiv  SCK = clk / (2 * (sckdiv + 1))    0x04 sckmode (CPOL bit1, CPHA bit0)
//   0x10 csid    0x14 csdef (idle level)    0x18 csmode (0 auto, 2 hold, 3 off)
//   0x40 fmt     bit2 LSB first, bit3 direction (1 = drop received data)
//   0x48 txdata  bit31 full      0x4C rxdata  bit31 empty
//   0x50 txmark  0x54 rxmark     0x70 ie      0x74 ip (bit0 tx < txmark, bit1 rx > rxmark)
`default_nettype none

module g1r1_spi (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         req,
    input  wire  [31:0] addr,
    input  wire         we,
    input  wire  [31:0] wdata,
    output logic        ack,
    output logic [31:0] rdata,
    output wire         irq,
    output logic        sck,
    output wire         mosi,
    input  wire         miso,
    output logic        cs_n
);
    logic [11:0] div;
    logic        cpol, cpha, csdef, lsb, dir;
    logic [1:0]  csmode;
    logic [2:0]  txmark, rxmark;
    logic [1:0]  ie;

    logic [7:0]  txf [0:7], rxf [0:7];
    logic [2:0]  twp, trp, rwp, rrp;
    logic [3:0]  tcnt, rcnt;
    wire  [1:0]  ip = {rcnt > {1'b0, rxmark}, tcnt < {1'b0, txmark}};
    assign irq = |(ie & ip);

    // shifter: 16 half-bit phases per byte
    logic        busy, dir_q, lsb_q, cpha_q;
    logic [3:0]  phase;
    logic [11:0] dcnt;
    logic [7:0]  sh, rx;
    assign mosi = lsb_q ? sh[0] : sh[7];
    wire   half_end = busy && (dcnt == 12'd0);
    wire   byte_end = half_end && (phase == 4'd15);
    wire   start    = !busy && (tcnt != 4'd0);
    // CPHA 0: sample on the first (odd) edge, shift on the second. CPHA 1: reversed.
    wire   edge1    = half_end && !phase[0];
    wire   edge2    = half_end &&  phase[0];
    wire   sample   = cpha_q ? edge2 : edge1;
    wire   shift    = cpha_q ? (edge1 && phase != 4'd0) : edge2;
    wire  [7:0] rx_n = lsb_q ? {miso, rx[7:1]} : {rx[6:0], miso};
    wire  [7:0] rx_b = sample ? rx_n : rx;

    wire acc     = req && !ack;
    wire txpush  = acc && we  && addr[6:2] == 5'h12 && tcnt != 4'd8;
    wire rxpop   = acc && !we && addr[6:2] == 5'h13 && rcnt != 4'd0;
    wire rxpush  = byte_end && !dir_q && rcnt != 4'd8;

    always_ff @(posedge clk) begin
        if (!rst_n) begin
            ack <= 1'b0; rdata <= '0; div <= 12'd3; {cpol, cpha} <= '0; csdef <= 1'b1; csmode <= 2'd0;
            lsb <= 1'b0; dir <= 1'b0; txmark <= '0; rxmark <= '0; ie <= '0;
            {twp, trp, rwp, rrp} <= '0; tcnt <= '0; rcnt <= '0;
            busy <= 1'b0; phase <= '0; dcnt <= '0; sh <= 8'hFF; rx <= '0;
            dir_q <= 1'b0; lsb_q <= 1'b0; cpha_q <= 1'b0; sck <= 1'b0; cs_n <= 1'b1;
        end else begin
            ack <= acc;
            if (acc) begin
                case (addr[6:2])
                    5'h00: rdata <= {20'd0, div};
                    5'h01: rdata <= {30'd0, cpol, cpha};
                    5'h05: rdata <= {31'd0, csdef};
                    5'h06: rdata <= {30'd0, csmode};
                    5'h10: rdata <= {12'd0, 4'd8, 12'd0, dir, lsb, 2'd0};
                    5'h12: rdata <= {tcnt == 4'd8, 31'd0};
                    5'h13: rdata <= {rcnt == 4'd0, 23'd0, rxf[rrp]};
                    5'h14: rdata <= {29'd0, txmark};
                    5'h15: rdata <= {29'd0, rxmark};
                    5'h1C: rdata <= {30'd0, ie};
                    5'h1D: rdata <= {30'd0, ip};
                    default: rdata <= '0;
                endcase
                if (we) case (addr[6:2])
                    5'h00: div <= wdata[11:0];
                    5'h01: {cpol, cpha} <= wdata[1:0];
                    5'h05: csdef  <= wdata[0];
                    5'h06: csmode <= wdata[1:0];
                    5'h10: {dir, lsb} <= wdata[3:2];
                    5'h14: txmark <= wdata[2:0];
                    5'h15: rxmark <= wdata[2:0];
                    5'h1C: ie     <= wdata[1:0];
                    default: ;
                endcase
            end
            if (txpush) begin txf[twp] <= wdata[7:0]; twp <= twp + 3'd1; end
            if (rxpop)  rrp <= rrp + 3'd1;
            if (rxpush) begin rxf[rwp] <= rx_b; rwp <= rwp + 3'd1; end
            tcnt <= tcnt + {3'd0, txpush} - {3'd0, start};
            rcnt <= rcnt + {3'd0, rxpush} - {3'd0, rxpop};

            // chip select: held in mode 2, per byte in mode 0, never cut mid-byte
            if (busy || start)       cs_n <= (csmode == 2'd3) ? csdef : !csdef;
            else                     cs_n <= (csmode == 2'd2) ? !csdef : csdef;

            if (start) begin
                busy <= 1'b1; phase <= '0; dcnt <= div; sh <= txf[trp]; trp <= trp + 3'd1;
                dir_q <= dir; lsb_q <= lsb; cpha_q <= cpha; sck <= cpol;
            end else if (busy) begin
                dcnt <= half_end ? div : dcnt - 12'd1;
                if (half_end) begin sck <= !sck; phase <= phase + 4'd1; end
                if (sample)   rx <= rx_n;
                if (shift)    sh <= lsb_q ? {1'b1, sh[7:1]} : {sh[6:0], 1'b1};
                if (byte_end) begin busy <= 1'b0; sck <= cpol; end
            end else sck <= cpol;
        end
    end
endmodule

`default_nettype wire
