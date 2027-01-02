#!/usr/bin/env python3
"""sram7.py OUTDIR: stand-ins for the chip's memory blocks in ASAP7.

ASAP7 has no memory blocks, and nobody offers a generator for it, so the sizes and speeds
here are ESTIMATES, not measurements:
  area     ASAP7's 6T bit cell is 2 gate pitches by 10 fins, 0.108 x 0.270 um. The array gets 20 % in
           both directions, plus 3 um for the decoder and 6 um for sense amplifiers and control.
           That gives 0.05 um2 per bit for a large block and 0.09 for a small one. A block with a second port: cells twice as wide
  access   150 ps + 0.25 ps per row + 0.25 ps per column in a typical chip; 1.6 times that in a slow
           one, 0.7 times in a fast one (about as much as ASAP7's own gates change)
  energy   1.7 pJ for 64 bits out of 8 KB, with the root of the size; leakage 10 pW per bit at 25 C
Writes per block: a .lef, a .lib per corner; and sram7.v: simulation models, and modules with
the names of IHP's blocks around them, so that the design's Verilog stays as it is."""
import math, os, sys

out = sys.argv[1]; os.makedirs(out, exist_ok=True)
# words, bits, rows, ports, bits per write enable
RAMS = [(512, 64, 256, 1, 8), (256, 48, 128, 1, 48), (2048, 64, 512, 1, 64), (64, 64, 64, 1, 64), (256, 64, 128, 1, 64),
        (512, 32, 128, 2, 32), (512, 8, 128, 2, 8), (256, 8, 64, 2, 8), (256, 16, 64, 2, 16)]
CORNERS = {"slow": (1.6, 0.63, 100, 10), "typ": (1.0, 0.70, 25, 1), "fast": (0.7, 0.77, 25, 1.5)}   # delay, V, C, leakage
PITCH = 0.096

def snap(v, g): return math.ceil(v / g - 1e-9) * g
def name(w, b, p): return f"aurora7_{p}p_{w}x{b}"

def pins(w, b, p, m):
    a = int(math.log2(w)); n = b // m
    if p == 1: return [("clk", 1, "c"), ("ce", 1, "i"), ("we", 1, "i"), ("addr", a, "i"), ("din", b, "i")] + ([("bwe", n, "i")] if n > 1 else []) + [("dout", b, "o")]
    return [("clk", 1, "c"), ("we", 1, "i"), ("waddr", a, "i"), ("din", b, "i"), ("re", 1, "i"), ("raddr", a, "i"), ("dout", b, "o")]

def size(w, b, rows, p, m):
    cols = w * b // rows; k = sum(n for _, n, _ in pins(w, b, p, m))
    x = snap(1.2 * cols * 0.270 * p + 3, 0.054 * 40); y = max(1.2 * rows * 0.108 + 6, k * PITCH + 1)
    return x, snap(y, 0.27 * 8), cols

def lef(r):
    w, b, rows, p, m = r; x, y, _ = size(*r); n = name(w, b, p)
    s = [f"VERSION 5.8 ;\nBUSBITCHARS \"[]\" ;\nMACRO {n}\n  CLASS BLOCK ;\n  FOREIGN {n} 0 0 ;\n  SYMMETRY X Y ;\n  SIZE {x:.3f} BY {y:.3f} ;"]
    k = 0
    for pn, bits, kind in pins(w, b, p, m):
        for i in range(bits):
            q = pn if bits == 1 else f"{pn}[{i}]"; c = 0.528 + k * PITCH; k += 1     # on the M4 tracks, 48 nm apart
            s.append(f"  PIN {q}\n    DIRECTION {'OUTPUT' if kind == 'o' else 'INPUT'} ;\n    USE {'CLOCK' if kind == 'c' else 'SIGNAL'} ;\n"
                     f"    PORT\n      LAYER M4 ;\n      RECT 0.000 {c - 0.012:.3f} 0.096 {c + 0.012:.3f} ;\n    END\n  END {q}")
    for net, use, off in (("VDD", "POWER", 0.0), ("VSS", "GROUND", 0.768)):
        rects, c = [], 0.528 + off
        while c < y - 0.5: rects.append(f"      RECT 0.480 {c - 0.048:.3f} {x - 0.480:.3f} {c + 0.048:.3f} ;"); c += 1.536
        s.append(f"  PIN {net}\n    DIRECTION INOUT ;\n    USE {use} ;\n    PORT\n      LAYER M4 ;\n" + "\n".join(rects) + f"\n    END\n  END {net}")
    s.append("  OBS\n" + "".join(f"      LAYER {l} ;\n      RECT {0 if l != 'M4' else 0.24:.3f} 0.000 {x:.3f} {y:.3f} ;\n" for l in ("M1", "M2", "M3", "M4")) + f"  END\nEND {n}\n\nEND LIBRARY")
    open(f"{out}/{n}.lef", "w").write("\n".join(s) + "\n")

def lib(r, corner):
    w, b, rows, p, m = r; x, y, cols = size(*r); n = name(w, b, p); f, volt, temp, leak = CORNERS[corner]
    acc = f * (150 + 0.25 * rows + 0.25 * cols); setup, hold = 50 * f, 15 * f
    e = 1700 * math.sqrt(w * b / 65536) * b / 64 * (volt / 0.7) ** 2               # fJ for one access
    t2 = lambda v, t="d": f'({t}) {{ index_1 ("10, 320"); index_2 ("1, 50"); values ("{v[0]:.2f}, {v[1]:.2f}", "{v[0]+5*f:.2f}, {v[1]+5*f:.2f}"); }}'
    s = [f'library ({n}_{corner}) {{\n  delay_model : table_lookup;\n  time_unit : "1ps";\n  voltage_unit : "1V";\n  current_unit : "1mA";\n  leakage_power_unit : "1nW";\n  pulling_resistance_unit : "1kohm";\n'
         f'  capacitive_load_unit (1, ff);\n  nom_process : 1;\n  nom_voltage : {volt};\n  nom_temperature : {temp};\n  slew_lower_threshold_pct_rise : 10;\n  slew_lower_threshold_pct_fall : 10;\n'
         f'  slew_upper_threshold_pct_rise : 90;\n  slew_upper_threshold_pct_fall : 90;\n  input_threshold_pct_rise : 50;\n  input_threshold_pct_fall : 50;\n  output_threshold_pct_rise : 50;\n  output_threshold_pct_fall : 50;\n'
         f'  default_max_transition : 320;\n  operating_conditions (c) {{ process : 1; voltage : {volt}; temperature : {temp}; }}\n  default_operating_conditions : c;\n'
         '  lu_table_template (d) { variable_1 : input_net_transition; variable_2 : total_output_net_capacitance; index_1 ("10, 320"); index_2 ("1, 50"); }\n'
         '  lu_table_template (k) { variable_1 : related_pin_transition; variable_2 : constrained_pin_transition; index_1 ("10, 320"); index_2 ("10, 320"); }\n'
         '  power_lut_template (e) { variable_1 : input_transition_time; index_1 ("10, 320"); }']
    for pn, bits, _ in pins(w, b, p, m):
        if bits > 1: s.append(f"  type ({pn}_t) {{ base_type : array; data_type : bit; bit_width : {bits}; bit_from : {bits-1}; bit_to : 0; downto : true; }}")
    s.append(f"  cell ({n}) {{\n    area : {x*y:.3f};\n    interface_timing : true;\n    dont_touch : true;\n    cell_leakage_power : {w*b*0.01*leak*p:.1f};")
    pw = lambda v, when="": f'      internal_power () {{ {when}rise_power (e) {{ values ("{v:.2f}, {v:.2f}"); }} fall_power (e) {{ values ("0, 0"); }} }}'
    for pn, bits, kind in pins(w, b, p, m):
        s.append(f"    pin ({pn}) {{" if bits == 1 else f"    bus ({pn}) {{\n      bus_type : {pn}_t;")
        s.append(f"      direction : {'output' if kind == 'o' else 'input'};")
        if kind == "c":
            s.append(f"      clock : true;\n      capacitance : 5;\n      min_period : {1.3*acc:.1f};")
            # ponytail: one energy per access, the same for reading and writing
            for when, v in ((("ce", e), ("!ce", 0.02 * e)) if p == 1 else (("we & re", 2 * e), ("we & !re", e), ("!we & re", e), ("!we & !re", 0.02 * e))): s.append(pw(v, f'when : "{when}"; '))
        elif kind == "i":
            c = lambda v: f'rise_constraint (k) {{ values ("{v:.1f}, {v:.1f}", "{v:.1f}, {v:.1f}"); }} fall_constraint (k) {{ values ("{v:.1f}, {v:.1f}", "{v:.1f}, {v:.1f}"); }}'
            s.append("      capacitance : 1;")
            for t, v in (("setup", setup), ("hold", hold)): s.append(f"      timing () {{ related_pin : \"clk\"; timing_type : {t}_rising; {c(v)} }}")
        else:
            v, t = (acc, acc + 20 * f), (12 * f, 60 * f)
            s.append(f"      max_capacitance : 50;\n      timing () {{\n        related_pin : \"clk\"; timing_type : rising_edge; timing_sense : non_unate;\n"
                     f"        cell_rise {t2(v)}\n        cell_fall {t2(v)}\n        rise_transition {t2(t)}\n        fall_transition {t2(t)}\n      }}")
        s.append("    }")
    open(f"{out}/{n}_{corner}.lib", "w").write("\n".join(s) + "\n  }\n}\n")

V = ["// Made by layout7/sram7.py. Memories for the ASAP7 trial, under the names of IHP's blocks.\n// The self test inputs that IHP builds into its blocks are selectors in front of ours."]
for r in RAMS:
    w, b, rows, p, m = r; n = name(w, b, p); a = int(math.log2(w)); k = b // m
    lef(r); [lib(r, c) for c in CORNERS]
    ports = ", ".join(f"{'output' if kind == 'o' else 'input'} {f'[{c-1}:0] ' if c > 1 else ''}{pn}" for pn, c, kind in pins(*(w, b, p, m)))
    V.append(f"`ifdef SYNTHESIS\n(* blackbox *)\n`endif\nmodule {n} ({ports});\n`ifndef SYNTHESIS\n    reg [{b-1}:0] mem [0:{w-1}]; reg [{b-1}:0] q; assign dout = q;")
    if p == 1:
        wr = f"for (int i = 0; i < {k}; i++) if (bwe[i]) mem[addr][{m}*i +: {m}] <= din[{m}*i +: {m}];" if k > 1 else "mem[addr] <= din;"
        V.append(f"    always @(posedge clk) if (ce) begin if (we) begin {wr} end else q <= mem[addr]; end\n`endif\nendmodule")
    else:
        V.append("    always @(posedge clk) begin if (we) mem[waddr] <= din; if (re) q <= mem[raddr]; end\n`endif\nendmodule")
    bus = f"[{b-1}:0]"; ad = f"[{a-1}:0]"
    def port(l):
        return (f"    input {l}_CLK, input {l}_MEN, input {l}_WEN, input {l}_REN, input {ad} {l}_ADDR, input {bus} {l}_DIN, input {l}_DLY, output {bus} {l}_DOUT, input {bus} {l}_BM,\n"
                f"    input {l}_BIST_CLK, input {l}_BIST_EN, input {l}_BIST_MEN, input {l}_BIST_WEN, input {l}_BIST_REN, input {ad} {l}_BIST_ADDR, input {bus} {l}_BIST_DIN, input {bus} {l}_BIST_BM")
    V.append(f"module RM_IHPSG13_{p}P_{w}x{b}_c2_bm_bist (\n" + ",\n".join(port(l) for l in "AB"[:p]) + ");")
    sel = lambda l, s: f"{l}_BIST_EN ? {l}_BIST_{s} : {l}_{s}"
    if p == 1:
        mask = f", .bwe({{{', '.join(f'bm[{m*i}]' for i in reversed(range(k)))}}})" if k > 1 else ""
        if k > 1: V.append(f"    wire {bus} bm = {sel('A', 'BM')};")
        V.append(f"    wire we = {sel('A', 'WEN')}, re = {sel('A', 'REN')};\n    {n} u (.clk(A_CLK), .ce(({sel('A', 'MEN')}) && (we || re)), .we(we), .addr({sel('A', 'ADDR')}), .din({sel('A', 'DIN')}){mask}, .dout(A_DOUT));")
    else:
        V.append(f"    wire aw = {sel('A', 'WEN')}, am = {sel('A', 'MEN')}, br = {sel('B', 'REN')}, bm = {sel('B', 'MEN')};\n    assign A_DOUT = '0;\n"
                 f"    {n} u (.clk(A_CLK), .we(aw && am), .waddr({sel('A', 'ADDR')}), .din({sel('A', 'DIN')}), .re(br && bm), .raddr({sel('B', 'ADDR')}), .dout(B_DOUT));")
    V.append("endmodule")
    x, y, _ = size(*r); print(f"{n}: {x:.1f} x {y:.1f} um, {x*y:.0f} um2, {x*y/w/b:.3f} um2 per bit")
open(f"{out}/sram7.v", "w").write("\n".join(V) + "\n")
