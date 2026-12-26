// pwm4: SPI-controlled 4-channel PWM controller (see ../SPEC.md).
// SPI mode 0, oversampled in the clk domain (clk >= 8 x SCK).
`default_nettype none

module pwm4 (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       spi_sck,
    input  wire       spi_cs_n,
    input  wire       spi_mosi,
    output wire       spi_miso,
    output reg  [3:0] pwm
);
    // ---------------- reset synchroniser (async assert, sync release)
    reg [1:0] rst_s;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) rst_s <= 2'b00;
        else        rst_s <= {rst_s[0], 1'b1};
    wire rst = ~rst_s[1];

    // ---------------- SPI input synchronisers
    reg [2:0] sck_s, cs_s;
    reg [1:0] mosi_s;
    always @(posedge clk)
        if (rst) begin
            sck_s <= 3'b000; cs_s <= 3'b111; mosi_s <= 2'b00;
        end else begin
            sck_s <= {sck_s[1:0], spi_sck};
            cs_s <= {cs_s[1:0], spi_cs_n};
            mosi_s <= {mosi_s[0], spi_mosi};
        end
    wire sck_rise = (sck_s[2:1] == 2'b01);
    wire sck_fall = (sck_s[2:1] == 2'b10);
    wire sel      = ~cs_s[1];
    wire cs_start = (cs_s[2:1] == 2'b10);

    // ---------------- registers
    reg [3:0] ctrl;
    reg [7:0] prescale;
    reg [7:0] duty0, duty1, duty2, duty3;

    function [7:0] rd_reg(input [6:0] a);
        case (a)
            7'h00: rd_reg = {4'b0, ctrl};
            7'h01: rd_reg = prescale;
            7'h02: rd_reg = duty0;
            7'h03: rd_reg = duty1;
            7'h04: rd_reg = duty2;
            7'h05: rd_reg = duty3;
            default: rd_reg = 8'h00;
        endcase
    endfunction

    // ---------------- SPI byte engine
    reg [2:0] bitcnt;
    reg [6:0] sh_in;
    reg [7:0] sh_out, tx_next;
    reg       first, rd;
    reg [6:0] addr;
    wire [7:0] byte_in = {sh_in, mosi_s[1]};

    always @(posedge clk)
        if (rst) begin
            bitcnt <= 3'd0; sh_in <= 7'd0; sh_out <= 8'h00; tx_next <= 8'h00;
            first <= 1'b0; rd <= 1'b0; addr <= 7'd0;
            ctrl <= 4'd0; prescale <= 8'd0;
            duty0 <= 8'd0; duty1 <= 8'd0; duty2 <= 8'd0; duty3 <= 8'd0;
        end else if (cs_start) begin
            bitcnt <= 3'd0; first <= 1'b1; sh_out <= 8'hA5;
        end else if (sel && sck_rise) begin
            sh_in <= byte_in[6:0];
            bitcnt <= bitcnt + 3'd1;
            if (bitcnt == 3'd7) begin
                if (first) begin
                    first <= 1'b0;
                    rd <= byte_in[7];
                    if (byte_in[7]) begin
                        tx_next <= rd_reg(byte_in[6:0]);
                        addr <= byte_in[6:0] + 7'd1;
                    end else begin
                        tx_next <= 8'h00;
                        addr <= byte_in[6:0];
                    end
                end else if (rd) begin
                    tx_next <= rd_reg(addr);
                    addr <= addr + 7'd1;
                end else begin
                    case (addr)
                        7'h00: ctrl <= byte_in[3:0];
                        7'h01: prescale <= byte_in;
                        7'h02: duty0 <= byte_in;
                        7'h03: duty1 <= byte_in;
                        7'h04: duty2 <= byte_in;
                        7'h05: duty3 <= byte_in;
                        default: ;
                    endcase
                    addr <= addr + 7'd1;
                end
            end
        end else if (sel && sck_fall) begin
            // after the 8th rising edge bitcnt is back at 0: present the next byte
            sh_out <= (bitcnt == 3'd0) ? tx_next : {sh_out[6:0], 1'b0};
        end
    assign spi_miso = sel & sh_out[7];

    // ---------------- PWM
    reg [7:0] pc, cnt;
    reg [3:0] en_a;
    reg [7:0] d0, d1, d2, d3;
    wire tick = (pc >= prescale);
    always @(posedge clk)
        if (rst) begin
            pc <= 8'd0; cnt <= 8'd0; en_a <= 4'd0;
            d0 <= 8'd0; d1 <= 8'd0; d2 <= 8'd0; d3 <= 8'd0; pwm <= 4'd0;
        end else begin
            pc <= tick ? 8'd0 : pc + 8'd1;
            if (tick) begin
                cnt <= cnt + 8'd1;
                if (cnt == 8'd255) begin       // next period starts: take the new settings
                    en_a <= ctrl;
                    d0 <= duty0; d1 <= duty1; d2 <= duty2; d3 <= duty3;
                end
            end
            pwm <= en_a & {cnt < d3, cnt < d2, cnt < d1, cnt < d0};
        end
endmodule

`default_nettype wire
