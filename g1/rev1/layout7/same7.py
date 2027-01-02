#!/usr/bin/env python3
"""same7.py A B [--break]: layout/same.py for the 7 nm trial. A and B are two stages as written by layout/netlist.tcl.
Checks that B is A with only buffers, inverters, delay cells, cell sizes and equivalent pins changed: every other cell
exists in both, with the same function, and each input comes from the same source with the same polarity once buffers
and inverters are looked through. Copies with the same inputs count as the cell they copy.
--break first rewires one cell of B, to show that a difference is found."""
import re, sys

CELL = re.compile(r"([A-Za-z0-9]+?)(x[p\d]+[a-zA-Z]*)?_ASAP7_75t_\w+$")
def base(m): c = CELL.match(m); return c[1] if c else m

def load(path, spoil=False):
    driver, cells, through = {}, {}, {}
    for line in open(path):
        name, master, *pins = line.rstrip("\n").split("\t")
        if name.startswith("port ") and master in ("INPUT", "OUTPUT", "INOUT"):
            if master == "INPUT": driver[pins[0]] = name
            else: cells[name] = ("port", {"": pins[0]})
            continue
        kind = base(master); ins = {}; outs = []
        for p in pins:
            pin, net = p[1:].rsplit("=", 1)
            if p[0] == "<": ins[pin] = net
            else: outs.append((pin, net))
        if re.match(r"(BUF|HB\d|INV|CKINVDC)", kind):
            for _, net in outs: through[net] = (ins["A"], "INV" in kind)
        elif kind.startswith("TIE"):
            for _, net in outs: driver[net] = kind[:5]
        elif not re.match(r"(TAPCELL|FILLER|DECAP)", kind):
            for pin, net in outs:
                if net != "-": driver[net] = f"{name}/{pin}"
            cells[name] = (kind, ins)
    def root(net):
        flip = False
        while net in through: net, i = through[net]; flip ^= i
        source = driver.get(net, "open")
        if flip and source.startswith("TIE"): return {"TIELO": "TIEHI", "TIEHI": "TIELO"}[source]
        return ("not " if flip else "") + source
    cells = {k: (c, {p: root(n) for p, n in i.items()}) for k, (c, i) in cells.items()}
    if spoil:
        n = next(k for k, v in cells.items() if v[0] == "AOI21" and len(set(v[1].values())) == 3); p = cells[n][1]
        p["A1"], p["B"] = p["B"], p["A1"]; print("broken on purpose:", n)
    return cells

def groups(cell, pins):
    """Inputs that may be exchanged without changing the function."""
    if re.match(r"(NAND|NOR|AND|OR|XOR|XNOR|HA|FA|MAJ)", cell): key = lambda p: ""
    elif re.match(r"(AO|OA)", cell): key = lambda p: p[0] if len(p) > 1 else ""      # B and C of an AO211 are alike
    else: key = lambda p: p
    g = {}
    for p, d in pins.items(): g.setdefault(key(p), []).append(d)
    return {k: sorted(v) for k, v in g.items()}

def signature(cell, pins): return cell, tuple(sorted((k, tuple(v)) for k, v in groups(cell, pins).items()))

def rename(cells, to):
    """Lets the cells in `to` stand for others: whoever listens to one of them now listens to its twin."""
    for c, i in cells.values():
        for p, d in i.items():
            flip, d0 = ("not ", d[4:]) if d.startswith("not ") else ("", d)
            n, _, out = d0.rpartition("/")
            if n in to: i[p] = f"{flip}{to[n]}/{out}"

def drop_copies(a, b):
    """The tools may copy a cell to share its load. A cell that only B has is a copy if A has one with the same function
    and the same inputs. Several clock switches with the same inputs in A count as one. Flip-flops are never taken as copies."""
    twin, first = {}, {}
    for n, (c, i) in a.items():
        k = signature(c, i)
        if c == "ICG" and k in first: twin[n] = first[k]
        else: first.setdefault(k, n)
    for cells in (a, b): rename(cells, twin)
    copies = 0
    while True:
        new = {n: first[k] for n in b.keys() - a.keys() if b[n][0][:3] not in ("DFF", "aur", "por") and (k := signature(*b[n])) in first}
        if not new: return copies
        for n in new: del b[n]
        rename(b, new := {n: twin.get(t, t) for n, t in new.items()}); copies += len(new)

a, b = load(sys.argv[1]), load(sys.argv[2], "--break" in sys.argv)
copies = drop_copies(a, b)
both = a.keys() & b.keys()
bad = [f"only in {'first' if n in a else 'second'}: {n} {a.get(n, b.get(n))[0]}" for n in sorted(a.keys() ^ b.keys())]
opened = 0
for n in both:
    (ca, pa), (cb, pb) = a[n], b[n]
    opened += sum(v.endswith("open") for v in pb.values())
    if ca != cb or groups(ca, pa) != groups(cb, pb): bad.append(f"{n}: {ca} {pa} / {cb} {pb}")
print(f"{len(both):,} logic cells, memory blocks and outputs compared, {copies} copied clock switches and gates, {opened} open inputs, {len(bad)} differences")
for x in bad[:12]: print("  ", x[:350])
print("SAME" if not bad else "DIFFERENT"); sys.exit(bool(bad))
