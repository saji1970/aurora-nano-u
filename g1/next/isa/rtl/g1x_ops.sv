// The Aurora glasses instructions: the arithmetic, without any processor around it.
// Three instructions on 64-bit registers, two sources, one result, no state of their own, so
// the operating system has nothing to save when it switches programs.
//
//   ag.blend rd, rs1, rs2   rs1: 4 picture pixels (RGB565). rs2[31:0]: how much of each pixel the text
//                           covers (4 x 0..255), rs2[47:32]: text colour (RGB565).
//                           rd: 4 pixels, each colour (p * (255 - a) + c * a) / 255, rounded.
//   ag.diff  rd, rs1, rs2   4 + 4 pixels (RGB565). rd: sum of |Y1 - Y2|, Y = 2 R + 2 G + B (0..219).
//   ag.dot8  rd, rs1, rs2   8 + 8 signed bytes. rd: sum of the 8 products, sign extended.
//
// Encoding: RISC-V opcode custom-0 (0001011), which the standard leaves to us; R format,
// funct3 = 111 (what a RoCC port expects for "reads rs1 and rs2, writes rd"), funct7 = operation.
// Result two clocks after the operands (STAGES = 2), a new instruction every clock.
`default_nettype none
module g1x_ops (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         valid_i,
    input  wire  [1:0]  op_i,          // 0 blend, 1 diff, 2 dot8
    input  wire  [63:0] a_i,
    input  wire  [63:0] b_i,
    output logic        valid_o,
    output logic [63:0] y_o
);
    logic [1:0]  op;
    logic        v1;
    // ---- first clock: multipliers and differences
    logic [13:0] r_d [4], g_d [4], b_d [4], r_q [4], g_q [4], b_q [4];
    logic [7:0]  sad_d [4], sad_q [4];
    logic signed [15:0] m_d [8], m_q [8];

    function automatic logic [7:0] luma(input logic [15:0] p);
        return 8'({p[15:11], 1'b0}) + 8'({p[10:5], 1'b0}) + 8'(p[4:0]);
    endfunction
    // x / 255, rounded: exact for every product of an 8-bit weight and a 6-bit colour
    function automatic logic [5:0] div255(input logic [13:0] x);
        logic [14:0] t;
        t = 15'(x) + 15'd128;
        return 6'((t + (t >> 8)) >> 8);
    endfunction

    for (genvar i = 0; i < 4; i++) begin : g_px
        wire [15:0] p = a_i[16*i +: 16], q = b_i[16*i +: 16], c = b_i[47:32];
        wire [7:0]  w = b_i[8*i +: 8], n = ~w;
        assign r_d[i] = 14'(p[15:11]) * n + 14'(c[15:11]) * w;
        assign g_d[i] = 14'(p[10:5])  * n + 14'(c[10:5])  * w;
        assign b_d[i] = 14'(p[4:0])   * n + 14'(c[4:0])   * w;
        wire [7:0] y1 = luma(p), y2 = luma(q);
        assign sad_d[i] = y1 > y2 ? y1 - y2 : y2 - y1;
    end
    for (genvar i = 0; i < 8; i++) begin : g_mul
        assign m_d[i] = $signed(a_i[8*i +: 8]) * $signed(b_i[8*i +: 8]);
    end
    // registers that are not needed stand still, to save power
    always_ff @(posedge clk) begin
        if (valid_i) op <= op_i;
        if (valid_i && op_i == 2'd0) begin r_q <= r_d; g_q <= g_d; b_q <= b_d; end
        if (valid_i && op_i == 2'd1) sad_q <= sad_d;
        if (valid_i && op_i == 2'd2) m_q <= m_d;
    end

    // ---- second clock: sums and rounding
    logic [63:0] y_d;
    always_comb begin
        automatic logic [9:0] s = '0;
        automatic logic signed [18:0] t = '0;
        for (int i = 0; i < 4; i++) s += 10'(sad_q[i]);
        for (int i = 0; i < 8; i++) t += 19'(m_q[i]);
        y_d = '0;
        case (op)
            2'd0: for (int i = 0; i < 4; i++) y_d[16*i +: 16] = {5'(div255(r_q[i])), div255(g_q[i]), 5'(div255(b_q[i]))};
            2'd1: y_d = 64'(s);
            default: y_d = 64'(t);
        endcase
    end
    always_ff @(posedge clk) if (v1) y_o <= y_d;
    always_ff @(posedge clk or negedge rst_n)
        if (!rst_n) {valid_o, v1} <= '0;
        else        {valid_o, v1} <= {v1, valid_i};
endmodule
`default_nettype wire
