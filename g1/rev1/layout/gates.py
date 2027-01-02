#!/usr/bin/env python3
"""gates.py LIB NETLIST NAMES > gates.v: turns a netlist written by netlist.tcl into plain Verilog
that Verilator simulates quickly, with every cell's function taken from the liberty file.
Buffers and inverters in front of a clock pin are looked through. A flip-flop behind a
clock switch becomes "if (enable)", which is what the switch does when the clock rises.
NAMES receives the instance names of the counters below. Use it on the netlist after synthesis, where all clocks arrive together.

With +activity=FILE the simulation writes, for one clock in 61, how often each flip-flop
changed, and each switch and each enable of a memory block was on, for layout/power.tcl.

The netlist is the design alone (aurora_g1r1_soc) or the whole chip (g1r1_chip). The chip gets
the simulation's extra port ram_phase and the names that sim/g1r1_chip_top.sv looks at.

The delay cells of g1r1_quarter_delay get the same quarter clock of delay as in the RTL
simulation; all other cells have none."""
import collections, os, re, sys

lib, netlist = sys.argv[1:3]
KEY = [int(x, 16) for x in open(os.environ.get("KEY", "build/boot_key.hex")).read().split()]      # the bits of rtl/g1r1_key.sv
cells, cell, pin = {}, None, None
for line in open(lib):
    m = re.match(r"\s*(cell|pin|ff|latch)\s*\(\"?([\w,]+)\"?\)", line)
    if m and m[1] == "cell": cell = cells[m[2]] = {"out": {}, "ff": None, "latch": None, "icg": False}; block = None
    elif m and m[1] == "pin": pin, block = m[2], "pin"
    elif m: block = m[1]; cell[block] = cell[block] or {}
    elif cell is not None:
        m = re.match(r'\s*(function|clear|preset|clocked_on|next_state|enable|data_in)\s*:\s*"(.*)"', line)
        if m and m[1] == "function" and block == "pin": cell["out"][pin] = m[2]
        elif m and block in ("ff", "latch") and m[1] != "function": cell[block].setdefault(m[1], m[2])   # the first: scan cells come again without their scan input
        elif "clock_gating_integrated_cell" in line: cell["icg"] = True

def expr(f, ins):
    return re.sub(r"\w+", lambda m: ins[m[0]], f).replace("!", "~").replace("*", "&").replace("+", "|")

ports, insts, tie, buf, icg = {}, [], {}, {}, {}
for line in open(netlist):
    name, master, *pins = line.rstrip("\n").split("\t")
    if name.startswith("port "):
        m = re.match(r"port (\w+)(?:\[(\d+)\])?$", name)
        ports.setdefault(m[1], (master, {}))[1][int(m[2]) if m[2] else None] = pins[0]
        continue
    p = [x[1:].rsplit("=", 1) for x in pins]
    ins = {k: v for k, v in p}; insts.append((name, master, ins))
    if master.startswith("sg13g2_tie"):
        for k, v in p: tie[v] = "1'b1" if "hi" in master else "1'b0"
    elif master == "aurora_keybit": i = int(re.search(r"g_key\W+(\d+)", name)[1]); tie[ins["Q"]] = f"1'b{KEY[i // 32] >> i % 32 & 1}"
    elif re.match(r"sg13g2_(buf|inv)_\d+$", master): buf[ins["Y" if "inv" in master else "X"]] = (ins["A"], "inv" in master)
    elif cells.get(master, {}).get("icg"): icg[ins["GCLK"]] = (ins["CLK"], ins["GATE"], name) if ins.get("SCE", "-") == "-" else (ins["CLK"], f"icg{len(icg)}", name, ins["GATE"], ins["SCE"])

CHIP = "CLK48" in ports
pads = {name: (master, ins) for name, master, ins in insts if master.startswith("sg13g2_IOPad")}
if CHIP:
    outside = {bits[None]: n for n, (_, bits) in ports.items()}
    CLK, PHASE = pads["pad_CLK48"][1]["p2c"], "ram_phase"
else: CLK, PHASE = ports["clk"][1][None], "n" + ports["ram_phase"][1][None]

def net(n): return "1'b0" if n == "-" else tie.get(n, "n" + n)
def clock(n):
    """root net, falling edge?, enable net or None"""
    flip, en = False, None
    while n in buf or n in icg:
        if n in buf: n, i = buf[n]; flip ^= i
        else:
            assert not flip and en is None, "switch behind an inverter or another switch"
            n, en = icg[n][:2]
    return n, flip, en

out = sys.stdout; decl = set(); body = []; flops = collections.defaultdict(list); act = []; ram = []; quarter = 0
W = body.append
for _, en, _, *test in icg.values():                       # a switch with a test input
    if test: decl.add(en); W(f"assign {net(en)} = {net(test[0])} | {net(test[1])};")
for name, (master, ins) in pads.items():
    assert name.startswith(("pad_", "pwr_")), f"{name}: a pad used as ordinary logic"
    if "pad" not in ins: continue                          # a supply pad
    pin = outside[ins["pad"]]
    if "c2p" in ins: W(f"assign {pin} = {net(ins['c2p_en']) + ' ? ' + net(ins['c2p']) + chr(32) + ': 1' + chr(39) + 'bz' if 'c2p_en' in ins else net(ins['c2p'])};")
    if ins.get("p2c", "-") != "-": decl.add(ins["p2c"]); W(f"assign {net(ins['p2c'])} = {pin};")
for name, master, ins in insts:
    if master.startswith("RM_"):
        v = collections.defaultdict(dict)
        for k, n in ins.items():
            m = re.match(r"(\w+?)(?:\[(\d+)\])?$", k); v[m[1]][int(m[2] or 0)] = n
        c = []; ram += [(name, k, net(v[k][0])) for k in v if re.match(r"[AB]_[MWR]EN$", k)]
        for k, bits in v.items():
            if k.endswith("CLK"):
                root, flip, en = clock(bits[0]); assert en is None and not flip; bits = {0: root}
            dout = k.endswith("DOUT")
            if dout: decl.update(n for n in bits.values() if n != "-")
            hi = max(bits)
            if dout and "-" in bits.values():
                for i in [i for i, n in bits.items() if n == "-"]: bits[i] = f"x{len(body)}_{k}_{i}"; decl.add(bits[i])
            c.append(f".{k}({{{', '.join(net(bits[i]) for i in range(hi, -1, -1))}}})")
        W(f"{master} \\{name.replace(chr(92), '')} ({', '.join(c)});"); continue
    c = cells.get(master)
    if c is None or master.startswith(("sg13g2_tie", "aurora_")) or c["icg"] or not c["out"]: continue
    g = {k: net(v) for k, v in ins.items()}
    if c["ff"] or c["latch"]:
        q = next(ins[p] for p, f in c["out"].items() if f == "IQ") if "IQ" in c["out"].values() else "-"
        reg = "q" + str(len(act) if c["ff"] else f"l{len(body)}")
        for p, f in c["out"].items():
            if ins.get(p, "-") != "-": decl.add(ins[p]); W(f"assign {net(ins[p])} = {'~' if f == 'IQN' else ''}{reg};")
        s = c["ff"] or c["latch"]; clr = expr(s["clear"], g) if "clear" in s else None
        W(f"logic {reg};")
        if c["ff"]:
            root, flip, en = clock(ins[s["clocked_on"]])
            if clr == "~1'b1": clr = None
            flops[root, flip, clr, en].append((reg, expr(s["next_state"], g))); act.append((name, master, reg, expr(s["next_state"], g), root, en))
        else: W(f"always_latch {'if (' + clr + ') ' + reg + ' = 0; else ' if clr else ''}if ({expr(s['enable'], g)}) {reg} = {expr(s['data_in'], g)};")
        continue
    if (m := re.search(r"u_(ck|rwds)\W.*g_delay\W+0\W", name)):
        phase = PHASE; clk = net(CLK); quarter += 1
        W(f"logic quarter{quarter}; assign {net(ins['X'])} = quarter{quarter};")
        W(f"always @(edge {phase}{' or edge ' + clk if m[1] == 'rwds' else ''}) quarter{quarter} <= {g['A']};"); decl.add(ins["X"]); continue
    for p, f in c["out"].items():
        if ins.get(p, "-") != "-": decl.add(ins[p]); W(f"assign {net(ins[p])} = {expr(f, g)};")
assert quarter == 2, "the two quarter delays were not found"
for (root, flip, clr, en), ff in flops.items():
    W(f"always_ff @({'negedge' if flip else 'posedge'} {net(root)}{' or posedge clr_' + str(len(body)) if clr else ''})")
    if clr: body.insert(0, f"wire clr_{len(body) - 1} = {clr};"); 
    if clr: W(f"  if (clr_{len(body) - 2}) begin {chr(10).join(r + ' <= 0;' for r, _ in ff)} end else")
    W(f"  {'if (' + net(en) + ') ' if en else ''}begin")
    for r, d in ff: W(f"    {r} <= {d};")
    W("  end")

head = []
print("`default_nettype wire\n// Generated by layout/gates.py\nmodule " + ("g1r1_chip (" if CHIP else
      "aurora_g1r1_soc #(parameter BOOTROM_FILE = \"\", TICK_DIV = 48, parameter bit HYPERRAM = 1) ("))
if CHIP: head.append("  input wire ram_phase")
for n, (io, bits) in ports.items():
    head.append(f"  {io.lower()} wire {'' if None in bits else f'[{max(bits)}:0] '}{n}")
    for i, b in bits.items():
        sig = n if i is None else f"{n}[{i}]"
        if b == "-" or CHIP: continue
        if io == "INPUT": decl.add(b); W(f"assign {net(b)} = {sig};")
        else: W(f"assign {sig} = {net(b)};")
print(",\n".join(head) + "\n);")
for n in sorted(decl):
    if n not in tie: print(f"wire {net(n)};")
print("\n".join(body))
if CHIP:
    en = lambda p: net(pads["pad_" + p][1]["c2p_en"])
    for n, p in (("ram_dq_oe", "MEM_DQ0"), ("ram_rwds_oe", "MEM_RWDS"), ("emmc_dat_oe", "EMMC_D0"), ("emmc_cmd_oe", "EMMC_CMD"), ("usb_dp_oe", "USB_DP")):
        print(f"wire {n} = {en(p)};")
    print(f"wire [17:0] disp_d_oe = {{{', '.join(en(f'DISP_D{i}') for i in range(17, -1, -1))}}};")
    print(f"wire [31:0] gpio_oe = {{1'b0, {', '.join(en(f'GPIO{i}') for i in range(30, 24, -1))}, {en('I2C_SDA')}, {en('I2C_SCL')}, {en('CAM_SDA')}, {en('CAM_SCL')}, 21'h0FE000}};")

# activity counters, on the main clock
main = net(CLK)
mine = [a for a in act if net(a[4]) == main]; sw = [(n, g) for c, g, n, *_ in icg.values() if net(clock(c)[0]) == main]
on = [g for _, g in sw] + [n for _, _, n in ram]
print(f"`ifdef ACTIVITY\nint unsigned seen = 0, tick = 0; int unsigned tq [{len(mine)}], ts [{len(on)}];")
def parts(rows):
    for i in range(0, len(rows), 500): yield rows[i:i + 500]
k = 0
for block in parts([(f"tq[{i}]", f"({a[2]} ^ ({a[3]})){' & ' + net(a[5]) if a[5] else ''}") for i, a in enumerate(mine)] + [(f"ts[{i}]", net(g) if i < len(sw) else g) for i, g in enumerate(on)]):
    print(f"always_ff @(posedge {main}) if (tick == 60) begin")
    for c, e in block: print(f"  {c} <= {c} + {{31'b0, {e}}};")
    print("end")
print(f"always_ff @(posedge {main}) begin tick <= tick == 60 ? 0 : tick + 1; if (tick == 60) seen <= seen + 1; end")
print("string afile; int fd;\nfinal if ($value$plusargs(\"activity=%s\", afile)) begin fd = $fopen(afile, \"w\"); $fdisplay(fd, \"%0d\", seen);")
print(f"  for (int i = 0; i < {len(mine)}; i++) $fdisplay(fd, \"%0d\", tq[i]);\n  for (int i = 0; i < {len(on)}; i++) $fdisplay(fd, \"%0d\", ts[i]);\n  $fclose(fd); end\n`endif\nendmodule")
with open(sys.argv[3], "w") as f:      # which counter belongs to which instance
    for a in mine: f.write(f"flop\t{a[0]}\n")
    for n, _ in sw: f.write(f"switch\t{n}\tGATE\n")
    for n, k, _ in ram: f.write(f"memory\t{n}\t{k}\n")
print(f"{len(insts):,} cells, {len(act):,} flip-flops, {len(icg):,} clock switches", file=sys.stderr)
