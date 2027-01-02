// Every square of 2 x 2 pixels behind the colour filter (one red, two green, one blue) becomes one colour
// pixel for the detector: 640 x 480 to 320 x 240, without guessing colours. Red and blue get their gain and the
// light is bent the way photos are (power 1/2.2 in seven straight pieces), because the detector learned from photos.
`default_nettype none
module g1e_bin (
    input  wire        clk, input wire rst_n,
    input  wire [1:0]  red_at,                                        // where red is: bit1 lower row, bit0 right column
    input  wire [7:0]  gain_r, input wire [7:0] gain_b,               // in 1/64
    input  wire        sof, input wire valid, input wire [9:0] x, input wire [8:0] y, input wire [7:0] pixel,
    output logic       out_valid, output logic [15:0] out_pixel
);
    function automatic logic [7:0] gain(input logic [7:0] v, input logic [7:0] g); logic [15:0] m; m = v * g; return |m[15:14] ? 8'hFF : m[13:6]; endfunction
    function automatic logic [7:0] bend(input logic [7:0] v);
        casez (v)
            8'b1???????: return 8'd186 + 8'((14'(v[6:0]) * 14'd70) >> 7);
            8'b01??????: return 8'd136 + 8'((13'(v[5:0]) * 13'd50) >> 6);
            8'b001?????: return 8'd99 + 8'((12'(v[4:0]) * 12'd37) >> 5);
            8'b0001????: return 8'd73 + 8'((10'(v[3:0]) * 10'd26) >> 4);
            8'b00001???: return 8'd53 + 8'((9'(v[2:0]) * 9'd20) >> 3);
            8'b000001??: return 8'd38 + 8'((7'(v[1:0]) * 7'd15) >> 2);
            default:     return 8'((8'(v[1:0]) * 8'd38) >> 2);
        endcase
    endfunction
    logic [55:0] line;  wire [63:0] row;                               // the upper row of the squares
    wire         put = valid && !y[0] && x[2:0] == 3'd7, get = valid && y[0] && x[2:0] == 3'd0;
    g1n_ram #(.WORDS(80)) u_row (.clk, .en(put || get), .we(put), .addr(x[9:3]), .din({pixel, line}), .dout(row));
    logic [7:0]  left;
    logic [1:0]  go;
    logic [3:0][7:0] s;                                                // the square: upper left, upper right, lower left, lower right
    logic [7:0]  r, g, b;
    wire  [7:0]  s_r = s[red_at], s_b = s[~red_at];
    wire  [8:0]  s_g = red_at[0] ^ red_at[1] ? 9'(s[0]) + 9'(s[3]) + 9'd1 : 9'(s[1]) + 9'(s[2]) + 9'd1;
    wire  [7:0]  c_r = bend(r), c_g = bend(g), c_b = bend(b);
    always_ff @(posedge clk) begin
        out_valid <= 1'b0; go <= {go[0], 1'b0};
        if (!rst_n || sof) go <= '0;
        else if (valid) begin
            line <= {pixel, line[55:8]}; left <= pixel;
            if (y[0] && x[0]) begin s <= {pixel, left, row[16*x[2:1] + 8 +: 8], row[16*x[2:1] +: 8]}; go[0] <= 1'b1; end
        end
        if (go[0]) begin r <= gain(s_r, gain_r); g <= s_g[8:1]; b <= gain(s_b, gain_b); end
        if (go[1]) begin out_valid <= rst_n; out_pixel <= {c_r[7:3], c_g[7:2], c_b[7:3]}; end
    end
endmodule
`default_nettype wire
