#!/usr/bin/env python3
"""lvs.py GDS PLACED [--break]: does the drawn layout connect what the design connects?
KLayout follows the metal and vias of the finished GDS and finds which cell pins hang together;
the pins' names come from the labels inside IHP's cells. PLACED, written by placed.tcl, says what
should hang together. Every net must match exactly: nothing open, nothing short.
The inside of IHP's cells, memory blocks and pads is not compared (IHP's own business).
The supply rings run through the pad cells and have gaps on purpose: a ring section counts as
connected if it has a bond pad of its own, since the board joins them.
Each bit of the owner's key (layout/key.py) is read from the wires too, and written to PLACED.key.
--break first removes one via, to show that an open wire is found. Needs pip: klayout."""
import collections, re, sys, time
import klayout.db as db

t0 = time.time()
def say(*a): print(f"[{time.time() - t0:5.0f} s]", *a, flush=True)
def pin(n): return re.sub(r"!$", "", n).replace("<", "[").replace(">", "]")

TURN = dict(R0="r0", R90="r90", R180="r180", R270="r270", MX="m0", MY="m90", MXR90="m45", MYR90="m135")
want, cells, unit = {}, {}, 0      # (cell, pin) -> net;  place -> (cell name, master)
for line in open(sys.argv[2]):
    f = line.rstrip("\n").split("\t")
    if f[0] == "units": unit = int(f[1]); continue
    name, master, x, y, orient, *pins = f
    cells[int(x), int(y), TURN[orient], master] = name
    for p in pins:
        p, n = p.split("=", 1)
        want[name, pin(p)] = n
masters = {k[3] for k in cells}
say(f"design: {len(cells)} cells, {len(want)} pins")

ly = db.Layout(); ly.read(sys.argv[1]); top = ly.top_cell()
METAL = {"M1": 8, "M2": 10, "M3": 30, "M4": 50, "M5": 67, "T1": 126, "T2": 134}
VIA = {"V1": 19, "V2": 29, "V3": 49, "V4": 66, "TV1": 125, "TV2": 133}
keep = {ly.layer(n, d) for n in METAL.values() for d in (0, 25)} | {ly.layer(n, 0) for n in VIA.values()}
for li in list(ly.layer_indexes()):
    if li not in keep: ly.clear_layer(li)
if top.shapes(ly.layer(8, 0)).size() == 0 and top.child_instances() == 1:      # a wrapper cell
    top = ly.cell(next(top.each_inst()).cell_index)
helpers = set()                    # the tool's via cells: their shapes go straight into the chip
for i in top.each_inst():
    if i.cell.name in masters: continue
    if i.cell.child_instances(): sys.exit(f"unexpected cell {i.cell.name}")
    helpers.add(i.cell.cell_index())
place = [(i.cell, t) for i in top.each_inst() if i.cell.cell_index() in helpers for t in i.cell_inst.each_trans()]
for cell, t in place:
    for l in keep:
        if not cell.shapes(l).is_empty(): top.shapes(l).insert(cell.shapes(l), t)
del place
if helpers: ly.delete_cells(list(helpers))
if "--break" in sys.argv:
    v = top.shapes(ly.layer(29, 0))        # a via standing alone, so of a signal and not of the supply
    s = next(s for s in v.each() if sum(1 for _ in v.each_touching(s.bbox().enlarged(2000, 2000))) == 1)
    b = s.bbox(); s.delete()
    say(f"BREAK: one via between Metal2 and Metal3 removed at {b.center() * ly.dbu}")
say(f"layout: {top.child_instances()} cells, {sum(top.shapes(l).size() for l in keep)} shapes on top")

l2n = db.LayoutToNetlist(db.RecursiveShapeIterator(ly, top, [])); l2n.threads = 4
L = {k: l2n.make_polygon_layer(ly.layer(n, 0), k) for k, n in {**METAL, **VIA}.items()}
order = ["M1", "V1", "M2", "V2", "M3", "V3", "M4", "V4", "M5", "TV1", "T1", "TV2", "T2"]
for k in order: l2n.connect(L[k])
for a, b in zip(order, order[1:]): l2n.connect(L[a], L[b])
for k, n in METAL.items(): l2n.connect(L[k], l2n.make_text_layer(ly.layer(n, 25), k + "text"))
l2n.extract_netlist()
nl = l2n.netlist(); nl.make_top_level_pins()
say("extracted")

c = nl.circuit_by_name(top.name); bad = collections.Counter(); seen = set(); nets = {}; bonded = collections.defaultdict(list)
def fault(kind, text):
    bad[kind] += 1
    if bad[kind] <= 12: print(f"  {kind}: {text}")
names = {}
on = collections.defaultdict(lambda: collections.defaultdict(list))      # cell -> net -> pins
for (n, p), net in want.items(): on[n][net].append(p)
RING = re.compile(r"sg13g2_(IOPad|Filler|Corner)")
for s in c.each_subcircuit():
    d = s.trans.disp; m = s.circuit_ref().name
    n = cells.get((round(d.x * unit), round(d.y * unit), str(s.trans.s_trans()).split()[0], m))
    if n is None: fault("cell not in the design", f"{m} at {d}")
    names[s.id()] = n
for n in set(cells.values()) - set(names.values()): fault("cell without a wire", n)
for net in c.each_net():
    here = set(); odd = []
    for r in net.each_subcircuit_pin():
        s = r.subcircuit(); n = names[s.id()]
        labels = [pin(p) for p in r.pin().name().split(",") if p]
        if s.circuit_ref().name.startswith("bondpad"): labels = ["pad"]     # has no label
        if s.circuit_ref().name == "aurora_keybit":      # joined to its one or its zero by layout/key.py: which?
            labels = [p for p in labels if not p.startswith("L_")]
            if not labels: continue
        if not labels: odd.append((n, s.circuit_ref().name)); continue
        for p in labels:
            if (n, p) in want: here.add((n, p))
            else: fault("pin not in the design", f"{n} {p}")
    if here and odd:                # a ring in a pad cell without a label: which net is it here?
        names_here = {want[h] for h in here}
        if len(names_here) == 1:
            net_here = next(iter(names_here))
            for n, m in odd[:]:
                if RING.match(m) and on[n].get(net_here): here |= {(n, p) for p in on[n][net_here]}; odd.remove((n, m))
    if odd and (here or len(odd) > 1): fault("wire touches the inside of a cell", f"{odd[:3]} with {sorted(here)[:3]}")
    if not here: continue
    seen |= here
    group = collections.defaultdict(list)
    for h in here: group[want[h] or f"(open) {h}"].append(h)
    if len(group) > 1: fault("short", "; ".join(f"{k} at {v[0]}" for k, v in list(group.items())[:4]))
    for k in group: nets.setdefault(k, []).append(sorted(group[k])[:2] + [len(group[k])])
    for k in group: bonded[k].append(any(n.startswith("IO_BOND_") for n, p in group[k]))
for k, v in nets.items():
    if len(v) > 1 and all(bonded[k]): print(f"  {k}: {len(v)} ring sections, each with its own bond pad"); continue
    if len(v) > 1: fault("open", f"{k} is in {len(v)} pieces: {sorted(v, key=lambda a: a[-1])[:3]}")
KEYS = [n for n, m in ((v, k[3]) for k, v in cells.items()) if m == "aurora_keybit"]
if KEYS:
    q = {}                          # a cell's Q hangs together with exactly one of its two halves
    for net in c.each_net():
        here = collections.defaultdict(set)
        for p in net.each_subcircuit_pin():
            if p.subcircuit().circuit_ref().name == "aurora_keybit": here[names[p.subcircuit().id()]] |= {x for x in p.pin().name().split(",")}
        for n, pins in here.items():
            if "Q" in pins: q[n] = pins - {"Q"}
    none = [n for n in KEYS if not q.get(n)]
    if len(none) == len(KEYS): print(f"  no key in this layout ({len(KEYS)} bits open)")
    else:
        w = [0] * 97
        for n in KEYS:
            v = q.get(n)
            if v not in ({"L_HI"}, {"L_LO"}): fault("key bit", f"{n}: {v}"); continue
            b = int(re.search(r"g_key\W+(\d+)", n)[1]); w[b // 32] |= (v == {"L_HI"}) << b % 32
        open(sys.argv[2] + ".key", "w").write("".join(f"{x:08x}\n" for x in w)); print(f"  key: {len(KEYS)} bits, written to {sys.argv[2]}.key")
ends = collections.Counter(want.values())
for k in want.keys() - seen:
    if want[k] and ends[want[k]] > 1: fault("pin without a wire", f"{k} should be on {want[k]}")
say(f"{len(nets)} nets and {len(seen)} pins compared")
print("differences:", dict(bad) or 0); sys.exit(1 if bad else 0)
