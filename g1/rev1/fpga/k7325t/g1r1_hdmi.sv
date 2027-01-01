// Aurora G1 rev 1 on an FPGA board: the chip's parallel RGB picture (640 x 400, g1r1_display.sv)
// on an HDMI or DVI screen as standard 640 x 480 at 60 Hz, with a black bar above and below.
//
// The chip sends 800 x 500 clocks per picture at clk / 2, the screen gets 800 x 525 at pclk. With
// clk = VCO / 21 and pclk = VCO / 40 both pictures take exactly the same time, so the picture
// needs no second buffer: the screen starts a line 21 lines after the chip and has nearly caught up at the
// end of the picture. 25 lines are stored. Other display timings than that do not work here.
`default_nettype none

module g1r1_hdmi (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         on,                   // the chip's display pins carry RGB
    input  wire         sck,                  // the pins: pixel clock, DE, HSYNC and VSYNC high active, RGB565
    input  wire         de,
    input  wire         vsync,
    input  wire  [15:0] rgb,

    input  wire         pclk,
    input  wire         prst_n,
    output wire  [9:0]  tmds_r, tmds_g, tmds_b
);
    // ------------------------------------------------ chip side: write the pixels, count lines
    (* ram_style = "block" *) logic [15:0] mem [0:16383];
    logic [13:0] wa;
    logic        sck_d, de_d, go, wen;
    logic [4:0]  line;
    logic [15:0] wd;
    logic [13:0] wa_q;
    wire         px = sck && !sck_d;          // the pins change when the pixel clock falls
    always_ff @(posedge clk) begin
        sck_d <= sck;
        wen   <= px && de; wd <= rgb; wa_q <= wa;
        if (wen) mem[wa_q] <= wd;
        if (!rst_n) begin wa <= '0; de_d <= 1'b0; go <= 1'b0; line <= '0; end
        else if (px) begin
            de_d <= de;
            if (de) wa <= wa + 14'd1;
            if (vsync) begin wa <= '0; line <= '0; end
            else if (de_d && !de && line != 5'd31) begin
                line <= line + 5'd1;
                if (line == 5'd20 && on) go <= !go;        // 21 lines are there
            end
        end
    end

    // ------------------------------------------------ screen side
    (* ASYNC_REG = "TRUE", keep *) logic [2:0] gs;
    (* ASYNC_REG = "TRUE", keep *) logic [1:0] os;
    logic [9:0]  x, y;
    logic [13:0] ra;
    logic [15:0] q;
    logic [6:0]  seen;                        // pictures the chip has not sent, so that an idle chip gives black
    wire         win = x < 10'd640 && y >= 10'd40 && y < 10'd440;
    wire         vis = x < 10'd640 && y < 10'd480;
    logic        v1, w1, h1, s1, v2, w2, h2, s2;
    logic [15:0] q2;
    wire         start = gs[2] ^ gs[1];
    always_ff @(posedge pclk) q <= mem[ra];
    always_ff @(posedge pclk) begin
        gs <= {gs[1:0], go}; os <= {os[0], on};
        if (!prst_n) begin x <= '0; y <= '0; ra <= '0; seen <= '0; end
        else begin
            if (x == 10'd799) begin x <= '0; y <= (y == 10'd524) ? 10'd0 : y + 10'd1; end
            else x <= x + 10'd1;
            // once per picture the chip says where it is. Move only if that is not the middle of line 39
            if (start && !(y == 10'd39 && x >= 10'd300 && x < 10'd500)) begin y <= 10'd39; x <= 10'd400; end
            if (start) seen <= 7'd127; else if (x == '0 && y == '0 && seen != '0) seen <= {1'b0, seen[6:1]};
            if (y == 10'd39) ra <= '0; else if (win) ra <= ra + 14'd1;
        end
        v1 <= vis; w1 <= win && os[1] && seen != '0;
        h1 <= !(x >= 10'd656 && x < 10'd752); s1 <= !(y >= 10'd490 && y < 10'd492);
        v2 <= v1; w2 <= w1; h2 <= h1; s2 <= s1; q2 <= q;
    end
    wire [15:0] p = w2 ? q2 : 16'd0;
    g1r1_tmds u_b (.clk(pclk), .rst_n(prst_n), .de(v2), .ctl({s2, h2}), .d({p[4:0], p[4:2]}),    .q(tmds_b));
    g1r1_tmds u_g (.clk(pclk), .rst_n(prst_n), .de(v2), .ctl(2'b00),    .d({p[10:5], p[10:9]}),  .q(tmds_g));
    g1r1_tmds u_r (.clk(pclk), .rst_n(prst_n), .de(v2), .ctl(2'b00),    .d({p[15:11], p[15:13]}), .q(tmds_r));
endmodule

// 8 bits to the 10-bit code of DVI 1.0, lowest bit first on the wire
module g1r1_tmds (
    input  wire        clk, input wire rst_n, input wire de, input wire [1:0] ctl, input wire [7:0] d,
    output logic [9:0] q
);
    function automatic logic [3:0] ones(input logic [7:0] v);
        ones = '0; for (int i = 0; i < 8; i++) ones += 4'(v[i]);
    endfunction
    wire [3:0] n1 = ones(d);
    wire       xn = n1 > 4'd4 || (n1 == 4'd4 && !d[0]);
    logic [8:0] m, mq;
    always_comb begin
        m[0] = d[0];
        for (int i = 1; i < 8; i++) m[i] = m[i-1] ^ d[i] ^ xn;
        m[8] = !xn;
    end
    logic       deq; logic [1:0] cq; logic signed [4:0] bq, cnt;   // ones minus zeros, halved
    wire signed [4:0] bal = $signed({1'b0, ones(m[7:0])}) - 5'sd4;
    always_ff @(posedge clk) begin
        mq <= m; bq <= bal; deq <= de; cq <= ctl;
        if (!rst_n) begin cnt <= '0; q <= 10'b1101010100; end
        else if (!deq) begin
            cnt <= '0;
            case (cq) 2'b00: q <= 10'b1101010100; 2'b01: q <= 10'b0010101011; 2'b10: q <= 10'b0101010100; default: q <= 10'b1010101011; endcase
        end else if (cnt == '0 || bq == '0) begin
            q   <= {!mq[8], mq[8], mq[8] ? mq[7:0] : ~mq[7:0]};
            cnt <= mq[8] ? cnt + bq : cnt - bq;
        end else if ((cnt > 0) == (bq > 0)) begin
            q   <= {1'b1, mq[8], ~mq[7:0]};
            cnt <= cnt + 5'(mq[8]) - bq;
        end else begin
            q   <= {1'b0, mq[8], mq[7:0]};
            cnt <= cnt - 5'(!mq[8]) + bq;
        end
    end
endmodule
`default_nettype wire
