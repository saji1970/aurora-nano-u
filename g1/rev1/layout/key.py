#!/usr/bin/env python3
"""key.py IN.gds PLACES KEY.hex OUT.gds: puts the owner's key into the finished layout.
   key.py --read IN.gds PLACES: prints the key that a layout holds, in the form of KEY.hex.

KEY.hex comes from scripts/bootkey.py (public half of the key, and the bit that keeps the debug port open).
PLACES has one line "bit x y orientation" for each cell aurora_keybit, in um (layout/places_key.tcl).
Two contacts (Via1) go into every such cell, on the one or on the zero. It takes minutes, and no gate and no
wire changes. Afterwards the file is read again and every bit is compared."""
import sys
import klayout.db as d
from keybit import CONTACTS, V1, W, H
N = 96 * 32 + 1
ORIENT = {"R0": d.Trans.R0, "MX": d.Trans.M0, "MY": d.Trans.M90, "R180": d.Trans.R180}

def places(path):
    r = {}
    for line in open(path):
        bit, x, y, o = line.split(); r[int(bit)] = (float(x), float(y), o)
    assert sorted(r) == list(range(N)), f"{len(r)} places instead of {N}"
    return r
def contacts(ly, place, value):
    """the contacts of a cell in the chip's coordinates; the place is its lower left corner"""
    x, y, o = place; t = ORIENT[o]
    box = d.DBox(0, 0, W, H).transformed(d.DTrans(t, 0, 0)); t = d.DTrans(t, x - box.left, y - box.bottom)
    return [d.DBox(a, b, a + 0.19, b + 0.19).transformed(t).to_itype(ly.dbu) for a, b in CONTACTS[value]]
def bits(path):
    w = [int(x, 16) for x in open(path).read().split()]
    assert len(w) == 97
    return [w[i // 32] >> i % 32 & 1 for i in range(N)]
def top(ly): return max(ly.top_cells(), key=lambda c: c.bbox().area())
def read(ly, where):
    cell = ly.cell("aurora_keybit"); real = set(); t = top(ly); l = ly.layer(*V1); r = []
    it = d.RecursiveInstanceIterator(ly, t); it.targets = [cell.cell_index()] if cell else []
    while not it.at_end():
        b = cell.dbbox(ly.layer(189, 0)) if ly.find_layer(189, 0) is not None and not cell.dbbox(ly.layer(189, 0)).empty() else d.DBox(0, 0, W, H)
        b = b.transformed(it.dtrans() * it.inst_dtrans()); real.add((round(b.left, 3), round(b.bottom, 3))); it.next()
    assert real == {(round(x, 3), round(y, 3)) for x, y, _ in where.values()}, "the places are not those of the cells in the layout"
    have = {(b.left, b.bottom) for b in (s.bbox() for s in t.shapes(l).each())}
    for i in range(N):
        n = [sum((b.left, b.bottom) in have for b in contacts(ly, where[i], v)) for v in (0, 1)]
        r.append(0 if n == [2, 0] else 1 if n == [0, 2] else None if n == [0, 0] else sys.exit(f"bit {i}: contacts {n}"))
    return r

def main():
    a = sys.argv[1:]; only = a[0] == "--read"; a = a[only:]
    ly = d.Layout(); ly.read(a[0]); where = places(a[1]); now = read(ly, where)
    if only:
        if None in now: sys.exit(f"{now.count(None)} of {N} bits have no contacts: no key in this layout")
        for w in range(97): print(f"{sum(b << i for i, b in enumerate(now[32 * w:32 * w + 32])):08x}")
        return
    want = bits(a[2])
    if set(now) != {None}: sys.exit("there is a key in this layout already")
    shapes = top(ly).shapes(ly.layer(*V1))
    for i in range(N):
        for b in contacts(ly, where[i], want[i]): shapes.insert(b)
    ly.write(a[3])
    ly = d.Layout(); ly.read(a[3]); assert read(ly, where) == want
    print(f"key.py: {N} bits in {a[3]}, read back and right; debug port {'ALWAYS OPEN' if want[-1] else 'closed'}")
if __name__ == "__main__": main()
