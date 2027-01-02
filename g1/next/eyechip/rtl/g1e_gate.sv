// The only way a picture leaves the chip. A pixel goes out only if
//   * a recording is under way: the same flip-flop lights the lamp,
//   * the lamp really burns (`lit`, measured, see g1e_lamp.sv) and the picture has the right shape (`bad`),
//   * no person was found in its cell of 32 x 32 or next to it, or the wearer allowed people in this picture.
// Otherwise plain grey goes out in its place. Grey, not a blur: a blurred face can often still be recognised.
`default_nettype none
module g1e_gate #(parameter int GX = 20, parameter int GY = 15) (
    input  wire             clk, input wire rst_n,
    input  wire             request, input wire allow, input wire [GX*GY-1:0] map,
    input  wire             lit, input wire bad,
    input  wire             sof, input wire valid, input wire [9:0] x, input wire [8:0] y, input wire [7:0] pixel,
    output logic            lamp, output logic open,
    output logic            out_valid, output logic [7:0] out_pixel, output logic out_last,
    output logic            fault                                   // this picture had grey for another reason than a person
);
    wire [4:0] cx = x[9:5]; wire [3:0] cy = y[8:5];
    logic covered;
    always_comb begin
        covered = 1'b0;
        for (int j = 0; j < GY; j++) for (int i = 0; i < GX; i++)
            if (i + 1 >= int'(cx) && i <= int'(cx) + 1 && j + 1 >= int'(cy) && j <= int'(cy) + 1) covered |= map[j * GX + i];
    end
    always_ff @(posedge clk) begin
        out_valid <= 1'b0; out_last <= 1'b0; out_pixel <= 8'h80;
        if (!rst_n) {lamp, open, fault} <= '0;
        else if (sof) begin lamp <= request; open <= request && allow; fault <= 1'b0; end
        else if (valid && lamp) begin
            out_valid <= 1'b1; out_last <= x == 10'd639 && y == 9'd479;
            if (!lit || bad) fault <= 1'b1;
            else if (!covered || open) out_pixel <= pixel;
        end else if (lamp && bad) fault <= 1'b1;
    end
endmodule
`default_nettype wire
