// The processor's side: SPI mode 0, sampled with clk (writes up to clk/8, reads up to clk/12).
//   write: 1rrrrrrr, then 4 bytes per register, lowest byte first
//   read:  0rrrrrrr, one empty byte, then 4 bytes per register
// r counts registers of 32 bit and goes up by itself. After register 3 a write goes on at 2, so that
// the whole detector can be sent in one go.
`default_nettype none
module g1e_spi (
    input  wire         clk, input wire rst_n,
    input  wire         sck, input wire cs_n, input wire mosi, output logic miso, output wire miso_oe,
    output logic        req, output logic we, output logic [6:0] idx, output logic [31:0] wdata, input wire ack, input wire [31:0] rdata
);
    logic [2:0]  sck_s, cs_s;  logic [1:0] mosi_s;
    logic [2:0]  bit_n;
    logic [7:0]  sh, out;
    logic [1:0]  byte_n;
    logic        have_cmd, dummy;
    logic [31:0] next;
    wire         rise = sck_s[2:1] == 2'b01 && !cs_s[1], fall = sck_s[2:1] == 2'b10 && !cs_s[1];
    wire  [7:0]  in = {sh[6:0], mosi_s[1]};
    assign miso = out[7]; assign miso_oe = !cs_s[1];
    wire  [6:0]  after = we && idx == 7'd3 ? 7'd2 : idx + 7'd1;
    always_ff @(posedge clk) begin
        sck_s <= {sck_s[1:0], sck}; cs_s <= {cs_s[1:0], cs_n}; mosi_s <= {mosi_s[0], mosi};
        if (!rst_n) begin
            {bit_n, sh, out, byte_n, have_cmd, dummy, next, req, we, idx, wdata} <= '0; cs_s <= '1;
        end else begin
            if (req && ack) begin req <= 1'b0; if (we) idx <= after; else next <= rdata; end
            if (cs_s[1]) begin bit_n <= '0; byte_n <= '0; have_cmd <= 1'b0; dummy <= 1'b0; out <= '0; end
            else if (rise) begin
                sh <= in; bit_n <= bit_n + 3'd1;
                if (bit_n == 3'd7) begin
                    if (!have_cmd) begin have_cmd <= 1'b1; we <= in[7]; idx <= in[6:0]; req <= !in[7]; end
                    else if (we) begin
                        wdata <= {in, wdata[31:8]}; byte_n <= byte_n + 2'd1; if (byte_n == 2'd3) req <= 1'b1;
                    end else if (!dummy) dummy <= 1'b1;
                    else byte_n <= byte_n + 2'd1;
                end
            end else if (fall) begin
                if (bit_n != 3'd0) out <= {out[6:0], 1'b0};
                else if (have_cmd && !we && dummy) begin
                    out <= next[8*byte_n +: 8];
                    if (byte_n == 2'd3) begin idx <= after; req <= 1'b1; end      // the next register, in time for its first byte
                end
            end
        end
    end
endmodule
`default_nettype wire
