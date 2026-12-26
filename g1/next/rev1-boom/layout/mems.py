#!/usr/bin/env python3
"""mems.py > mems.sv : the memories of medium BOOM (names and sizes from Chipyard's seq_mems.json) out of
IHP's ready-made SG13G2 blocks. For size and speed only: what a two-port block returns when the same
word is read and written at once was not checked."""
# name: depth, width, mask bits per lane (0 = none), one port or two, IHP blocks [(depth, width)]
M = {
    "tag_array_ext":       (64, 88, 22, 1, [(64, 64)] * 2),     # data cache tags
    "array_0_0_0_ext":     (512, 64, 0, 2, [(512, 32)] * 2),    # data cache, 4 of them
    "tag_array_0_ext":     (64, 80, 20, 1, [(64, 64)] * 2),     # instruction cache tags
    "dataArrayWay_0_ext":  (512, 64, 0, 1, [(512, 64)]),        # instruction cache, 4
    "hi_us_0_ext":         (256, 4, 1, 2, [(256, 8)]),          # branch prediction from here
    "table_ext":           (128, 44, 11, 2, [(256, 32), (256, 16)]),
    "table_0_ext":         (256, 48, 12, 2, [(256, 32), (256, 16)]),
    "table_1_ext":         (128, 52, 13, 2, [(256, 32)] * 2),
    "meta_0_ext":          (128, 124, 31, 2, [(256, 32)] * 4),
    "btb_0_ext":           (128, 56, 14, 2, [(256, 32)] * 2),
    "ebtb_ext":            (128, 40, 0, 2, [(256, 32), (256, 8)]),
    "meta_0_0_ext":        (32, 120, 0, 2, [(64, 32)] * 4),
    "ghist_0_ext":         (32, 72, 0, 2, [(64, 32), (64, 32), (64, 22)]),
    "l2_tlb_ram_0_ext":    (512, 45, 0, 1, [(512, 32), (512, 16)]),
}
log = lambda n: (n - 1).bit_length()
name = lambda p, d, w: f"RM_IHPSG13_{p}P_{d}x{w}_" + ("c3" if (p, w) == (1, 8) else "c2") + ("" if (p, d, w) == (2, 64, 32) else "_bm_bist")
bist = lambda s, d, w: (f", .{s}_BIST_CLK(1'b0), .{s}_BIST_EN(1'b0), .{s}_BIST_MEN(1'b0), .{s}_BIST_WEN(1'b0), .{s}_BIST_REN(1'b0)"
                        f", .{s}_BIST_ADDR({log(d)}'d0), .{s}_BIST_DIN({w}'d0), .{s}_BIST_BM({w}'d0)")

def blackbox(p, d, w):
    out = []
    for s in "AB"[:p]:
        a = f"[{log(d)-1}:0]"; b = f"[{w-1}:0]"
        out += [f"input {s}_CLK, {s}_MEN, {s}_WEN, {s}_REN, {s}_DLY", f"input {a} {s}_ADDR", f"input {b} {s}_DIN", f"output {b} {s}_DOUT"]
        if "bist" in name(p, d, w):
            out += [f"input {b} {s}_BM", f"input {s}_BIST_CLK, {s}_BIST_EN, {s}_BIST_MEN, {s}_BIST_WEN, {s}_BIST_REN",
                    f"input {a} {s}_BIST_ADDR", f"input {b} {s}_BIST_DIN, {s}_BIST_BM"]
    return f"(* blackbox *)\nmodule {name(p, d, w)} (" + ", ".join(out) + ");\nendmodule"

def module(n):
    depth, width, lane, ports, blocks = M[n]; a = f"[{log(depth)-1}:0]"; d = f"[{width-1}:0]"
    total = sum(w for _, w in blocks); assert total >= width
    mask = f", input [{width//lane-1}:0] " if lane else ""
    if ports == 1:
        head = f"input {a} RW0_addr, input RW0_clk, input {d} RW0_wdata, output {d} RW0_rdata, input RW0_en, RW0_wmode" + (mask + "RW0_wmask" if lane else "")
        wd, rd, wm = "RW0_wdata", "RW0_rdata", "RW0_wmask"
    else:
        head = f"input {a} R0_addr, input R0_clk, output {d} R0_data, input R0_en, input {a} W0_addr, input W0_clk, input {d} W0_data, input W0_en" + (mask + "W0_mask" if lane else "")
        wd, rd, wm = "W0_data", "R0_data", "W0_mask"
    s = [f"module {n} ({head});", f"  wire [{total-1}:0] d = {{{total-width+1}'d0, {wd}}};", f"  wire [{total-1}:0] q; assign {rd} = q[{width-1}:0];"]
    bits = ", ".join(f"{{{lane}{{{wm}[{i}]}}}}" for i in reversed(range(width // lane))) if lane else f"{{{width}{{1'b1}}}}"
    s.append(f"  wire [{total-1}:0] m = {{{total-width+1}'d0, {bits}}};"); at = 0
    for i, (bd, bw) in enumerate(blocks):
        r = f"[{at+bw-1}:{at}]"; at += bw; pad = log(bd) - log(depth); ad = lambda x: f"{{{pad}'d0, {x}}}" if pad else x; k = name(ports, bd, bw); hb = "bist" in k
        if ports == 1:
            s.append(f"  {k} u{i} (.A_CLK(RW0_clk), .A_MEN(RW0_en), .A_WEN(RW0_wmode), .A_REN(!RW0_wmode), .A_ADDR({ad('RW0_addr')}), .A_DIN(d{r}), .A_BM(m{r}), .A_DLY(1'b1), .A_DOUT(q{r}){bist('A', bd, bw)});")
        else:   # A reads, B writes
            s.append(f"  {k} u{i} (.A_CLK(R0_clk), .A_MEN(R0_en), .A_WEN(1'b0), .A_REN(1'b1), .A_ADDR({ad('R0_addr')}), .A_DIN({bw}'d0), .A_DLY(1'b1), .A_DOUT(q{r})"
                     + (f", .A_BM({bw}'d0){bist('A', bd, bw)}" if hb else "")
                     + f", .B_CLK(W0_clk), .B_MEN(W0_en), .B_WEN(1'b1), .B_REN(1'b0), .B_ADDR({ad('W0_addr')}), .B_DIN(d{r}), .B_DLY(1'b1), .B_DOUT()"
                     + (f", .B_BM(m{r}){bist('B', bd, bw)}" if hb else "") + ");")
    return "\n".join(s + ["endmodule"])

print("// made by mems.py")
for k in sorted({(p, *b) for _, _, _, p, bl in M.values() for b in bl} | {(2, 1024, 16)}): print(blackbox(*k))
for n in M: print(module(n))
print(f"""// 2048 x 8 with two bits per lane: the odd words in the upper half of a 1024 x 16 block
module data_ext (input [10:0] R0_addr, input R0_clk, output [7:0] R0_data, input R0_en, input [10:0] W0_addr, input W0_clk, input [7:0] W0_data, input W0_en, input [3:0] W0_mask);
  wire [15:0] q; reg hi; wire [7:0] m = {{{{2{{W0_mask[3]}}}}, {{2{{W0_mask[2]}}}}, {{2{{W0_mask[1]}}}}, {{2{{W0_mask[0]}}}}}};
  always @(posedge R0_clk) if (R0_en) hi <= R0_addr[10];
  assign R0_data = hi ? q[15:8] : q[7:0];
  {name(2, 1024, 16)} u0 (.A_CLK(R0_clk), .A_MEN(R0_en), .A_WEN(1'b0), .A_REN(1'b1), .A_ADDR(R0_addr[9:0]), .A_DIN(16'd0), .A_DLY(1'b1), .A_DOUT(q), .A_BM(16'd0){bist('A', 1024, 16)},
    .B_CLK(W0_clk), .B_MEN(W0_en), .B_WEN(1'b1), .B_REN(1'b0), .B_ADDR(W0_addr[9:0]), .B_DIN({{2{{W0_data}}}}), .B_DLY(1'b1), .B_DOUT(), .B_BM({{m & {{8{{W0_addr[10]}}}}, m & {{8{{!W0_addr[10]}}}}}}){bist('B', 1024, 16)});
endmodule
// 128 x 4, too small for a block: flip-flops
module hi_us_ext (input [6:0] R0_addr, input R0_clk, output [3:0] R0_data, input R0_en, input [6:0] W0_addr, input W0_clk, input [3:0] W0_data, input W0_en, input [3:0] W0_mask);
  reg [3:0] mem [0:127]; reg [3:0] q; assign R0_data = q; integer i;
  always @(posedge R0_clk) if (R0_en) q <= mem[R0_addr];
  always @(posedge W0_clk) for (i = 0; i < 4; i = i + 1) if (W0_en && W0_mask[i]) mem[W0_addr][i] <= W0_data[i];
endmodule
// only for messages in simulation
module rob_debug_inst_mem_ext (input [4:0] R0_addr, input R0_clk, output [63:0] R0_data, input R0_en, input [4:0] W0_addr, input W0_clk, input [63:0] W0_data, input W0_en, input [1:0] W0_mask);
  assign R0_data = 64'd0;
endmodule""")
