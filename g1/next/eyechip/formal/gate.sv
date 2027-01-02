// Two gates see two scenes that differ only where nothing may be seen: in covered cells of a picture the wearer did not
// open, while nothing is recorded, while the lamp does not burn, and after the picture has lost its shape.
// Proved for pictures and maps of any content, pixels in any order and for any length of time: the two gates give the
// same outputs in every clock, nothing comes out while the lamp flip-flop is off, and only the wearer opens a picture.
module gate_proof #(parameter LEAK = 0) (
    input wire clk, input wire request, input wire allow, input wire [299:0] map_in, input wire sof, input wire valid, input wire lit, input wire bad,
    input wire [9:0] x, input wire [8:0] y, input wire [7:0] a, input wire [7:0] b
);
    logic rst_n = 1'b0; always_ff @(posedge clk) rst_n <= 1'b1;
    logic [299:0] map; always_ff @(posedge clk) if (sof || !rst_n) map <= map_in;      // changes only at the start of a picture, as in g1e_core
    wire oa, ob, la, lb, va, vb, ea, eb, fa, fb; wire [7:0] pa, pb;
    g1e_gate ga (.clk, .rst_n, .request, .allow, .map, .lit, .bad, .sof, .valid, .x, .y, .pixel(a), .lamp(la), .open(oa), .out_valid(va), .out_pixel(pa), .out_last(ea), .fault(fa));
    g1e_gate gb (.clk, .rst_n, .request, .allow, .map, .lit, .bad, .sof, .valid, .x, .y, .pixel(b), .lamp(lb), .open(ob), .out_valid(vb), .out_pixel(pb), .out_last(eb), .fault(fb));
    logic rec = 0, bare = 0;                                          // counted here on our own
    always_ff @(posedge clk) if (!rst_n) {rec, bare} <= 0; else if (sof) begin rec <= request; bare <= request && allow; end
    wire [511:0] m = {212'd0, map}; wire [4:0] cx = x[9:5]; wire [3:0] cy = y[8:5];
    function automatic logic at(input logic [511:0] g, input logic [4:0] i, input logic [3:0] j); return g[9'(j) * 9'd20 + 9'(i)]; endfunction
    wire l = cx != 0, r = cx != 19, u = cy != 0, d = cy != 14;
    wire near = at(m, cx, cy) || (l && at(m, cx - 5'd1, cy)) || (r && at(m, cx + 5'd1, cy))
        || (u && (at(m, cx, cy - 4'd1) || (l && at(m, cx - 5'd1, cy - 4'd1)) || (r && at(m, cx + 5'd1, cy - 4'd1))))
        || (d && (at(m, cx, cy + 4'd1) || (l && at(m, cx - 5'd1, cy + 4'd1)) || (r && at(m, cx + 5'd1, cy + 4'd1))));
    always_comb begin
        assume (!valid || (x < 640 && y < 480));                       // g1e_camera gives no others
        if (LEAK == 0) assume (a == b || (near && !bare) || !rec || !lit || bad);
    end
    always_ff @(posedge clk) if (rst_n) begin
        same_out:  assert (la == lb && va == vb && ea == eb && oa == ob && pa == pb && fa == fb);
        lamp_on:   assert (!va || la || $past(sof));
        by_wearer: assert (oa == bare && la == rec && (!oa || la));
    end
    always_ff @(posedge clk) grey: cover (rst_n && va && pa == 8'h80 && la && !fa);
    always_ff @(posedge clk) shown: cover (rst_n && va && oa && pa == 8'h12);
endmodule
