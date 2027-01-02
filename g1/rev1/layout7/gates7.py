#!/usr/bin/env python3
"""gates7.py LIBDIR NETLIST NAMES > gates.v: the netlist of the 7 nm trial (written by layout/netlist.tcl) as plain
Verilog that Verilator simulates quickly, with every cell's function from ASAP7's library files. The
same idea as layout/gates.py for 130 nm: buffers and inverters in front of a clock pin are looked through, and a
flip-flop behind a clock switch becomes "if (enable)". For the netlist after synthesis.

NAMES gets the names of the flip-flops, switches and memories whose activity the simulation counts (+activity=FILE,
one clock in 61), for layout7/report.tcl."""
import collections, glob, gzip, re, sys

libdir, netlist, names = sys.argv[1:4]
cells, cell, pin, block = {}, None, None, None
for path in sorted(glob.glob(f"{libdir}/asap7sc7p5t_*_RVT_TT_nldm_2*.lib*")):
    for line in gzip.open(path, "rt") if path.endswith(".gz") else open(path):
        m = re.match(r"\s*(cell|pin|ff|latch)\s*\(\"?([\w,]+)\"?\)", line)
        if m and m[1] == "cell": cell = cells[m[2]] = {"out": {}, "ff": None, "latch": None}; block = None
        elif m and m[1] == "pin": pin, block = m[2], "pin"
        elif m: block = m[1]; cell[block] = {}
        elif cell is not None and (m := re.match(r'\s*(function|clear|preset|clocked_on|next_state|enable|data_in)\s*:\s*"(.*)"', line)):
            if m[1] == "function" and block == "pin": cell["out"][pin] = m[2]
            elif block in ("ff", "latch") and m[1] != "function": cell[block][m[1]] = m[2]

def expr(f, ins): return re.sub(r"\w+", lambda m: ins[m[0]], f).replace("!", "~").replace("*", "&").replace("+", "|")

ports, insts, tie, buf, icg = {}, [], {}, {}, {}
KEY = [int(x, 16) for x in open("build/boot_key.hex").read().split()]
for line in open(netlist):
    name, master, *pins = line.rstrip("\n").split("\t")
    if name.startswith("port "):
        m = re.match(r"port (\w+)(?:\[(\d+)\])?$", name)
        ports.setdefault(m[1], (master, {}))[1][int(m[2]) if m[2] else None] = pins[0]; continue
    ins = dict(x[1:].rsplit("=", 1) for x in pins); insts.append((name, master, ins))
    if (m := re.search(r"g_key\W+(\d+)\W.*u_k$", name)): i = int(m[1]); tie[ins["L"]] = f"1'b{KEY[i // 32] >> i % 32 & 1}"    # the owner's key
    elif master.startswith("TIE"): tie[next(iter(ins.values()))] = "1'b1" if master.startswith("TIEHI") else "1'b0"
    elif re.match(r"(BUF|HB|INV|CKINV)", master): buf[ins["Y"]] = (ins["A"], "INV" in master)
    elif master.startswith("ICG"): icg[ins["GCLK"]] = (ins["CLK"], ins["ENA"], name, ins["SE"]); assert ins["SE"] != "-", f"{name}: open test input"

def net(n): return "1'b0" if n == "-" else tie.get(n, "n" + n)
def clock(n):
    flip, en = False, []
    while n in buf or n in icg:
        if n in buf: n, i = buf[n]; flip ^= i
        else:
            assert not flip, "a switch behind an inverter"
            g = icg[n]; en.append(net(g[1]) if net(g[3]) == "1'b0" else f"({net(g[1])} | {net(g[3])})"); n = g[0]
    return n, flip, " & ".join(sorted(en))

decl, body, flops, act, ram, quarter = set(), [], collections.defaultdict(list), [], [], 0
W = body.append
for name, master, ins in insts:
    g = {k: net(v) for k, v in ins.items()}
    if master.startswith("aurora7_"):
        v = collections.defaultdict(dict)
        for k, n in ins.items(): m = re.match(r"(\w+?)(?:\[(\d+)\])?$", k); v[m[1]][int(m[2] or 0)] = n
        c = []
        for k, bits in v.items():
            if k == "clk":
                root, flip, en = clock(bits[0]); assert not flip and not en; bits = {0: root}
            if k == "dout":
                for i, n in bits.items():
                    if n == "-": bits[i] = f"x{len(body)}_{i}"
                decl.update(bits.values())
            if k in ("ce", "we", "re"): ram.append((name, k, net(bits[0])))
            c.append(f".{k}({{{', '.join(net(bits[i]) for i in range(max(bits), -1, -1))}}})")
        W(f"{master} m{len(body)} ({', '.join(c)});"); continue
    c = cells[master]
    if master.startswith(("TIE", "ICG")) or not c["out"]: continue
    if c["ff"] or c["latch"]:
        s = c["ff"] or c["latch"]; reg = f"q{len(act)}" if c["ff"] else f"l{len(body)}"; W(f"logic {reg};")
        for p, f in c["out"].items():                       # the first state variable is IQN for flip-flops, IQ for latches
            if ins.get(p, "-") != "-": decl.add(ins[p]); W(f"assign {net(ins[p])} = {'' if f == ('IQN' if c['ff'] else 'IQ') else '~'}{reg};")
        if c["ff"]:
            edge = s["clocked_on"].replace("(", "").replace(")", ""); root, flip, en = clock(ins["CLK"]); flip ^= edge.startswith("!")
            rst = [(expr(s[k], g), v) for k, v in (("clear", 0), ("preset", 1)) if k in s]
            rst = tuple((r, v) for r, v in rst if r != "~1'b1"); assert len(rst) < 2, f"{name}: set and reset"
            d = expr(s["next_state"], g); flops[root, flip, rst, en].append((reg, d)); act.append((name, reg, d, root, en))
        else: W(f"always_latch if ({expr(s['enable'], g)}) {reg} = {expr(s['data_in'], g)};")
        continue
    if (m := re.search(r"u_(ck|rwds)\W.*g_delay\W+0\W", name)) and master.startswith("HB4"):
        clk, phase = net(ports["clk"][1][None]), net(ports["ram_phase"][1][None]); quarter += 1; decl.add(ins["Y"])
        W(f"logic quarter{quarter}; assign {net(ins['Y'])} = quarter{quarter};")
        W(f"always @(edge {phase}{' or edge ' + clk if m[1] == 'rwds' else ''}) quarter{quarter} <= {g['A']};"); continue
    for p, f in c["out"].items():
        if ins.get(p, "-") != "-": decl.add(ins[p]); W(f"assign {net(ins[p])} = {expr(f, g)};")
assert quarter == 2, "the two quarter delays were not found"
for i, ((root, flip, rst, en), ff) in enumerate(flops.items()):
    if rst: body.insert(0, f"wire r{i} = {rst[0][0]};")
    W(f"always_ff @({'negedge' if flip else 'posedge'} {net(root)}{f' or posedge r{i}' if rst else ''})")
    if rst: W(f"  if (r{i}) begin {chr(10).join(f'{r} <= {rst[0][1]};' for r, _ in ff)} end else")
    W(f"  {f'if ({en}) ' if en else ''}begin {chr(10).join(f'{r} <= {d};' for r, d in ff)} end")

print("// Made by layout7/gates7.py\nmodule aurora_g1r1_soc #(parameter BOOTROM_FILE = \"\", TICK_DIV = 48, parameter bit HYPERRAM = 1) (")
head = []
for n, (io, bits) in ports.items():
    head.append(f"  {io.lower()} wire {'' if None in bits else f'[{max(bits)}:0] '}{n}")
    for i, b in bits.items():
        if b == "-": continue
        sig = n if i is None else f"{n}[{i}]"
        if io == "INPUT": decl.add(b); W(f"assign {net(b)} = {sig};")
        else: W(f"assign {sig} = {net(b)};")
print(",\n".join(head) + "\n);"); print("\n".join(f"wire {net(n)};" for n in sorted(decl) if n not in tie)); print("\n".join(body))

main = net(ports["clk"][1][None]); mine = [a for a in act if net(a[3]) == main]
sw = [(g[2], g[1]) for c, g in icg.items() if net(clock(c)[0]) == main]; on = [net(g) for _, g in sw] + [n for _, _, n in ram]
print(f"int unsigned seen = 0, tick = 0; int unsigned tq [{len(mine)}], ts [{len(on)}];")
rows = [(f"tq[{i}]", f"(({a[1]} ^ ({a[2]})){' & ' + a[4] if a[4] else ''})") for i, a in enumerate(mine)] + [(f"ts[{i}]", g) for i, g in enumerate(on)]
for i in range(0, len(rows), 500):
    print(f"always_ff @(posedge {main}) if (tick == 60) begin"); print("\n".join(f"  {c} <= {c} + {{31'b0, {e}}};" for c, e in rows[i:i + 500])); print("end")
print(f"always_ff @(posedge {main}) begin tick <= tick == 60 ? 0 : tick + 1; if (tick == 60) seen <= seen + 1; end\nstring afile; int fd;")
print("final if ($value$plusargs(\"activity=%s\", afile)) begin fd = $fopen(afile, \"w\"); $fdisplay(fd, \"%0d\", seen);")
print(f"  for (int i = 0; i < {len(mine)}; i++) $fdisplay(fd, \"%0d\", tq[i]);\n  for (int i = 0; i < {len(on)}; i++) $fdisplay(fd, \"%0d\", ts[i]);\n  $fclose(fd); end\nendmodule")
with open(names, "w") as f:
    for a in mine: f.write(f"flop\t{a[0]}\tQN\n")
    for n, _ in sw: f.write(f"switch\t{n}\tENA\n")
    for n, k, _ in ram: f.write(f"memory\t{n}\t{k}\n")
print(f"{len(insts):,} cells, {len(act):,} flip-flops, {len(icg):,} clock switches", file=sys.stderr)
