// The camera's pins: 8 bit parallel, pclk sampled with clk (at least 4 clocks per pixel), one byte per pixel as
// it comes from the colour filter. Counts the pixels of every line and the lines of every picture. A picture
// of another shape would shift the covers, so it is marked `bad` and is neither looked at nor recorded.
`default_nettype none
module g1e_camera #(parameter int W = 640, parameter int H = 480) (
    input  wire         clk, input wire rst_n, input wire vs_low,      // vsync is low during the picture
    input  wire         pclk, input wire vsync, input wire href, input wire [7:0] d,
    output logic        sof, output logic eol, output logic eof,       // start and end of a picture, end of a line
    output logic        valid, output logic [9:0] x, output logic [8:0] y, output logic [7:0] pixel,
    output logic        bad
);
    logic [2:0] p, v, h; logic [1:0][7:0] q;
    logic [9:0] nx; logic [9:0] ny; logic on;
    wire up = v[1] && !v[2], down = !v[1] && v[2];
    always_ff @(posedge clk) begin
        p <= {p[1:0], pclk}; v <= {v[1:0], vsync ^ vs_low}; h <= {h[1:0], href}; q <= {q[0], d};
        sof <= 1'b0; eol <= 1'b0; eof <= 1'b0; valid <= 1'b0;
        if (!rst_n) begin p <= '0; v <= '1; h <= '0; on <= 1'b0; nx <= '0; ny <= '0; bad <= 1'b1; x <= '0; y <= '0; pixel <= '0; end
        else if (up) begin sof <= 1'b1; on <= 1'b1; nx <= '0; ny <= '0; bad <= 1'b0; end
        else if (on) begin
            if (p[1] && !p[2] && h[1]) begin
                if (int'(nx) < W && int'(ny) < H) begin valid <= 1'b1; x <= nx; y <= ny[8:0]; pixel <= q[1]; nx <= nx + 10'd1; end
                else bad <= 1'b1;
            end
            if (!h[1] && h[2]) begin eol <= 1'b1; if (int'(nx) != W) bad <= 1'b1; nx <= '0; if (!(&ny)) ny <= ny + 10'd1; end
            if (down) begin eof <= 1'b1; on <= 1'b0; if (int'(ny) != H) bad <= 1'b1; end
        end
    end
endmodule
`default_nettype wire
