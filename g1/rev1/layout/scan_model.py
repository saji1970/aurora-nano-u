#!/usr/bin/env python3
"""scan_model.py NETLIST LIB OUT: the logic between the scan flip-flops, for scan_faults.cpp.
NETLIST is the chip after layout/scan.tcl, written by netlist.tcl. What a tester knows in scan
mode is a constant here: the input pins it holds, the test port's settings, and the outputs of the
SRAM blocks, which still show the last word of the memory test. Everything else that is not in a
chain is unknown."""
import re, sys
netlist, lib, out = sys.argv[1:4]
plain = lambda n: n.replace("\\", "")
func, cell, block = {}, None, None
for line in open(lib):
    m = re.match(r"\s*(cell|pin|ff|latch)\s*\(\"?([\w,]+)\"?\)", line)
    if m and m[1] == "cell": cell, block = m[2], None; func[cell] = {}
    elif m: pin, block = m[2], m[1]
    elif (m := re.match(r'\s*function\s*:\s*"(.*)"', line)) and block == "pin": func[cell][pin] = m[1]
insts, drv = {}, {}
for line in open(netlist):
    name, master, *pins = line.rstrip("\n").split("\t")
    if name.startswith("port "): continue
    p = {x[1:].rsplit("=", 1)[0]: x.rsplit("=", 1)[1] for x in pins}; insts[name] = (master, p)
    for x in pins:
        if x[0] == ">" and x[-2:] != "=-": drv[x.rsplit("=", 1)[1]] = (name, x[1:].rsplit("=", 1)[0])
ids, const = {"-": 0}, {}
def net(n): return ids.setdefault(n, len(ids))
const[0] = 0
tables = {}
def table(master, pin):
    if (master, pin) not in tables:
        f = func[master][pin]; names = sorted(set(re.findall(r"[A-Za-z_]\w*", f)))
        code = compile(f.replace("!", "~").replace("*", "&").replace("+", "|"), "f", "eval")
        t = sum((eval(code, {}, {n: k >> i & 1 for i, n in enumerate(names)}) & 1) << k for k in range(1 << len(names)))
        tables[master, pin] = names, t
    return tables[master, pin]
gates, flops, special, rst = [], {}, 0, None
for n, (m, p) in insts.items():
    q = plain(n)
    if m.startswith("sg13g2_tie"):
        for x in p.values(): const[net(x)] = int("hi" in m)
    elif m.startswith("sg13g2_sdfrbpq"): flops[n] = p
    elif m.startswith("sg13g2_dfrbpq"):
        r = re.search(r"u_test[./](ctl|test)\[(\d+)\]", q)
        if r and p.get("Q", "-") != "-": const[net(p["Q"])] = int((r[1], r[2]) in (("ctl", "2"), ("test", "15")))
    elif m.startswith("sg13g2_IOPad"):
        if "c2p" not in p and p.get("p2c", "-") != "-":
            if q.endswith("pad_RST_N"): rst = net(p["p2c"])
            elif not re.search(r"CLK48|RWDS", q): const[net(p["p2c"])] = int(q.endswith("_N"))       # JTAG_TRST_N, keys high
    elif m.startswith("RM_"):
        for k, x in p.items():
            if "DOUT[" in k and x != "-": const[net(x)] = 1 - int(re.search(r"\[(\d+)\]", k)[1]) % 2
    elif "lgcp" in m or not func.get(m): pass
    else:
        for pin in func[m]:
            if p.get(pin, "-") == "-": continue
            names, t = table(m, pin)
            gates.append((net(p[pin]), t, [net(p[i]) for i in names]))
tied = lambda x: drv.get(x) and insts[drv[x][0]][0].startswith("sg13g2_tiehi")
def gate_of(x):                                             # the enable of the clock switch in front, or -1
    while x in drv:
        n, _ = drv[x]; m, p = insts[n]
        if "lgcp" in m: return net(p["GATE"])
        if not re.match(r"sg13g2_buf_", m): return -1
        x = p["A"]
    return -1
follow, first = {}, []
for n, p in flops.items(): follow[p["SCD"]] = n
heads = {}
for n, p in flops.items():
    d = drv[p["SCD"]][0]
    if d not in flops: heads[int(re.search(r"u_sin\W.*\[(\d+)\]", plain(d))[1])] = n
chains = []
for c in sorted(heads):
    x, l = heads[c], []
    while x: l.append(x); x = follow.get(flops[x]["Q"])
    chains.append(l)
assert sum(map(len, chains)) == len(flops), "a flip-flop is in no chain"
for p in flops.values(): net(p["Q"]), net(p["D"]), gate_of(p["CLK"])      # number the last wires before they are counted
with open(out, "w") as f:
    f.write(f"{len(ids)} {len(gates)} {len(flops)} {len(chains)} {rst}\n{' '.join(str(len(c)) for c in chains)}\n")
    for l in chains:
        for n in l:
            p = flops[n]; f.write(f"{net(p['Q'])} {net(p['D'])} {gate_of(p['CLK'])} {int(not tied(p['RESET_B']))}\n")
    for o, t, i in gates: f.write(f"{o} {t} {len(i)} {' '.join(map(str, i))}\n")
    f.write(f"{len(const)}\n" + "".join(f"{k} {v}\n" for k, v in const.items()))
with open(out + ".names", "w") as f: f.writelines(plain(n) + "\n" for l in chains for n in l)      # line = number in scan_tb's messages
print(f"scan_model.py: {len(gates):,} logic cells, {len(flops):,} scan flip-flops in {len(chains)} chains of {max(map(len, chains)):,} at most")
