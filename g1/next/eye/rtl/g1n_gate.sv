// The only way a picture leaves the eye. Pixels go out only while a recording is
// under way, and the same flip-flop lights the recording lamp. Pixels in a cell of
// 16 x 16 in which a person was found, or next to one, are replaced by plain grey.
// Grey, not a blur: a blurred face can often still be recognised.
// The wearer can allow people to be seen, for one picture: `allow` comes from a switch on the glasses.
// formal/gate.sv proves that what lies under a covered cell has no effect on any output.
`default_nettype none
module g1n_gate #(
    parameter int W = 320, parameter int H = 240,
    localparam int GX = W / 16, localparam int GY = H / 16
) (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               request,        // record the next whole picture
    input  wire               allow,          // and leave people uncovered in it
    input  wire [GX*GY-1:0]   map,            // cells with a person
    input  wire               sof,            // one clock, before the first pixel of a picture
    input  wire               valid,
    input  wire [15:0]        pixel,
    output logic              lamp,
    output logic              open,           // this picture shows people
    output logic              out_valid,
    output logic [15:0]       out_pixel,
    output logic              out_last
);
    logic [$clog2(W)-1:0] x;
    logic [$clog2(H)-1:0] y;
    logic                 full;               // the picture is complete, wait for the next one
    localparam int CX = $clog2(GX), CY = $clog2(GY);
    wire [CX-1:0] cx = CX'(x >> 4);
    wire [CY-1:0] cy = CY'(y >> 4);
    logic covered;
    always_comb begin
        covered = 1'b0;
        for (int j = 0; j < GY; j++) for (int i = 0; i < GX; i++)
            if (i + 1 >= int'(cx) && i <= int'(cx) + 1 && j + 1 >= int'(cy) && j <= int'(cy) + 1) covered |= map[j * GX + i];
    end
    wire last = int'(x) == W - 1 && int'(y) == H - 1;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            {lamp, open, out_valid, out_last} <= '0; out_pixel <= '0; x <= '0; y <= '0; full <= 1'b1;
        end else begin
            out_valid <= 1'b0; out_last <= 1'b0; out_pixel <= '0;
            if (sof) begin
                lamp <= request; open <= request && allow; x <= '0; y <= '0; full <= 1'b0;
            end else if (valid && !full) begin
                x <= int'(x) == W - 1 ? '0 : x + 1'b1;
                if (int'(x) == W - 1) y <= y + 1'b1;
                if (last) full <= 1'b1;
                if (lamp) begin out_valid <= 1'b1; out_pixel <= covered && !open ? 16'h8410 : pixel; out_last <= last; end
            end
        end
    end
endmodule
`default_nettype wire
