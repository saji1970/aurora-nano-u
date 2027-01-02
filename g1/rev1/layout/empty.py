#!/usr/bin/env python3
"""layout/empty.py NETLIST [LEAST]: parts of the design that give out nothing but constants.

NETLIST comes from layout/netlist.tcl. Synthesis left four memories of the CPU out without an error (see
layout/ihp130_sram.sv): all that was left of them was buffers with a constant 0 at the input. This lists every part
(a module of the design) with LEAST (8) or more outputs that holds nothing else, and every clock that stands still."""
import collections, re, sys
least = int(sys.argv[2]) if len(sys.argv) > 2 else 8
const = {}; cells = []; driven = set()
for l in open(sys.argv[1]):
    f = l.rstrip("\n").split("\t"); pins = dict(p.split("=", 1) for p in f[2:] if "=" in p); cells.append((f[0], f[1], pins))
    for p, n in pins.items():
        if p[0] == ">": driven.add(n)
        if p == ">L_LO": const[n] = 0
        if p == ">L_HI": const[n] = 1
total = collections.Counter(n.rsplit("/", 1)[0] if "/" in n else "(top)" for n, k, _ in cells if "_tie" not in k)
dead = collections.Counter(); more = True; seen = set()
while more:
    more = False
    for i, (name, kind, pins) in enumerate(cells):
        if i in seen or not re.search(r"_(buf|inv)_|_dlygate", kind): continue
        a = pins.get("<A"); y = pins.get(">X") or pins.get(">Y")
        if a in const and y:
            const[y] = const[a] ^ ("_inv_" in kind); seen.add(i); more = True
            dead[name.rsplit("/", 1)[0] if "/" in name else "(top)"] += 1
bad = 0
for part, n in dead.most_common():
    if n >= least and n == total[part]: print(f"{n:6} constant outputs  {part}"); bad += 1
still = 0
for name, kind, pins in cells:
    for p, n in pins.items():
        if re.fullmatch(r"<(CLK|GATE|GATE_N|CLK_N|A_CLK|B_CLK)", p) and (n in const or n not in driven):
            still += 1
            if still <= 20: print(f"clock stands still  {name} ({kind})")
print(f"empty.py: {len(cells):,} cells, {bad} parts with nothing but constants, {still} cells with a clock that stands still")
