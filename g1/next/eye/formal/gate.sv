// Two gates see two different scenes. The scenes differ only inside covered cells
// (a cell with a person, or next to one) of a picture the wearer did not open, and anywhere while no
// recording is asked for.
// Proved for pictures and maps of any content and for any length of time:
//   the two gates give the same outputs in every clock, nothing comes out while the lamp is off, and a picture
//   is open only if the wearer allowed it at its start.
module gate_proof #(parameter LEAK = 0) (
    input wire clk, input wire request, input wire allow, input wire [299:0] map_in, input wire sof, input wire valid,
    input wire [15:0] a, input wire [15:0] b
);
    logic rst_n = 1'b0; always_ff @(posedge clk) rst_n <= 1'b1;
    // the map only changes at the start of a picture, as in g1n_eye
    logic [299:0] map; always_ff @(posedge clk) if (sof || !rst_n) map <= map_in;
    wire oa, ob, la, lb, va, vb, ea, eb; wire [15:0] pa, pb;
    g1n_gate ga (.clk, .rst_n, .request, .allow, .open(oa), .map, .sof, .valid, .pixel(a), .lamp(la), .out_valid(va), .out_pixel(pa), .out_last(ea));
    g1n_gate gb (.clk, .rst_n, .request, .allow, .open(ob), .map, .sof, .valid, .pixel(b), .lamp(lb), .out_valid(vb), .out_pixel(pb), .out_last(eb));
    // where we are in the picture, counted here on our own
    logic [8:0] sx = 0; logic [7:0] sy = 0; logic on = 0, rec = 0, bare = 0;
    always_ff @(posedge clk) if (!rst_n) begin sx <= 0; sy <= 0; on <= 0; rec <= 0; bare <= 0; end
        else if (sof) begin sx <= 0; sy <= 0; on <= 1; rec <= request; bare <= request && allow; end
        else if (valid && on) begin sx <= sx == 319 ? 0 : sx + 1; if (sx == 319) begin sy <= sy == 239 ? 0 : sy + 1; if (sy == 239) on <= 0; end end
    // cells next to this one, clipped at the edges of the picture
    logic near;
    wire [511:0] m = {212'd0, map};           // no undefined bits when a neighbour lies outside
    wire [4:0] cx = sx[8:4]; wire [3:0] cy = sy[7:4];
    function automatic logic cell_at(input logic [511:0] g, input logic [4:0] i, input logic [3:0] j); return g[9'(j) * 9'd20 + 9'(i)]; endfunction
    wire l = cx != 0, r = cx != 19, u = cy != 0, d = cy != 14;
    assign near = cell_at(m, cx, cy) || (l && cell_at(m, cx - 5'd1, cy)) || (r && cell_at(m, cx + 5'd1, cy))
        || (u && (cell_at(m, cx, cy - 4'd1) || (l && cell_at(m, cx - 5'd1, cy - 4'd1)) || (r && cell_at(m, cx + 5'd1, cy - 4'd1))))
        || (d && (cell_at(m, cx, cy + 4'd1) || (l && cell_at(m, cx - 5'd1, cy + 4'd1)) || (r && cell_at(m, cx + 5'd1, cy + 4'd1))));
    always_comb if (LEAK == 0) assume (a == b || (near && !bare) || !rec);
    always_ff @(posedge clk) if (rst_n) begin
        same_out:  assert (la == lb && va == vb && ea == eb && oa == ob && pa == pb);
        lamp_on:   assert (!va || la);
        by_wearer: assert (oa == bare && (!oa || la));
        // needed for the proof over any time
        assert (ga.x == sx && gb.x == sx && ga.full == !on && gb.full == !on && la == rec && lb == rec && sx < 320 && sy < 240);
        assert (!on || (ga.y == sy && gb.y == sy));
    end
    always_ff @(posedge clk) seen: cover (rst_n && va && pa == 16'h8410 && la);
    always_ff @(posedge clk) shown: cover (rst_n && va && oa && pa == 16'h1234);
endmodule
