#!/usr/bin/env python3
"""same.py A B [--break]: compares two stages of the layout, as written by netlist.tcl.
Checks that B is A with only buffers, inverters, delay cells, cell sizes and equivalent
pins changed: every other logic cell must exist in both, with the same function, and
each input must come from the same source with the same polarity once buffers and
inverters are looked through. Antenna diodes, which only hang on a wire, are left out. --break first rewires one cell of B, to show that a
difference is found."""
import re, sys

BUFFER = re.compile(r"sg13g2_(buf|dlygate4sd\d|inv)_\d+$")
def base(m): return re.sub(r"_\d+$", "", m) if m.startswith("sg13g2_") else m

def load(path, spoil=False):
    driver, cells, through = {}, {}, {}
    for line in open(path):
        name, master, *pins = line.rstrip("\n").split("\t")
        if name.startswith("port ") and master in ("INPUT", "OUTPUT", "INOUT"):
            if master == "INPUT": driver[pins[0]] = name
            else: cells[name] = ("port", {"": pins[0]})
            continue
        ins = {}; outs = []
        for p in pins:
            pin, net = p[1:].rsplit("=", 1)
            if p[0] == "<": ins[pin] = net
            else: outs.append((pin, net))
        if BUFFER.match(master):
            for _, net in outs: through[net] = (ins["A"], "_inv_" in master)
            continue
        tie = master.startswith("sg13g2_tie")
        for pin, net in outs:
            if net != "-": driver[net] = master[:12] if tie else f"{name}/{pin}"
        if not tie and "fill" not in master.lower() and not re.match("sg13g2_antennanp|bondpad|sg13g2_(Corner|IOPad.*Vdd|IOPad.*Vss)", master): cells[name] = (base(master), ins)
    def root(net):
        flip = False
        while net in through: net, i = through[net]; flip ^= i
        return ("not " if flip else "") + driver.get(net, "open")
    cells = {k: (c, {p: root(n) for p, n in i.items()}) for k, (c, i) in cells.items()}
    # The clock tree doubles a clock switch when its flip-flops are far apart ("clone_1_name"). A copy with the same
    # function and the same inputs is the same switch; any other one stays in the list and shows up as a difference
    copy = {k: m[1] for k in cells if (m := re.match(r"clone_\d+_(.+)", k)) and cells.get(m[1]) == cells[k]}
    if copy:
        for k in copy: del cells[k]
        def first(s):
            flip, d = ("not ", s[4:]) if s.startswith("not ") else ("", s)
            n, _, pin = d.rpartition("/"); return f"{flip}{copy[n]}/{pin}" if n in copy else s
        cells = {k: (c, {p: first(d) for p, d in i.items()}) for k, (c, i) in cells.items()}
        print(f"{len(copy)} doubled clock switches, each with the inputs of the first")
    if spoil:
        n = next(k for k, v in cells.items() if v[0] == "sg13g2_a21oi"); p = cells[n][1]
        p["A1"], p["B1"] = p["B1"], p["A1"]; print("broken on purpose:", n)
    return cells

def groups(cell, pins):
    """Inputs that may be exchanged without changing the function."""
    if re.match(r"sg13g2_(nand|nor|and|or|xor|xnor)", cell): key = lambda p: "N" if p.endswith("_N") else ""
    elif re.match(r"sg13g2_(a|o)\d", cell): key = lambda p: p[0]
    else: key = lambda p: p
    g = {}
    for p, d in pins.items(): g.setdefault(key(p), []).append(d)
    return {k: sorted(v) for k, v in g.items()}

a, b = load(sys.argv[1]), load(sys.argv[2], "--break" in sys.argv)
both = a.keys() & b.keys()
bad = [f"only in {'first' if n in a else 'second'}: {n} {a.get(n, b.get(n))[0]}" for n in sorted(a.keys() ^ b.keys())]
opened = 0
for n in both:
    (ca, pa), (cb, pb) = a[n], b[n]
    opened += sum(v.endswith("open") for v in pb.values())
    if ca != cb or groups(ca, pa) != groups(cb, pb): bad.append(f"{n}: {ca} {pa} / {cb} {pb}")
print(f"{len(both):,} logic cells, memory blocks and outputs compared, {opened} open inputs, {len(bad)} differences")
for x in bad[:12]: print("  ", x[:350])
print("SAME" if not bad else "DIFFERENT")
