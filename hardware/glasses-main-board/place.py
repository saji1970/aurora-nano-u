"""Place every part on a real KiCad board, check that it fits, and write the board and placement.json.

    ./run.sh python3 place.py            (KiCad 10 in Docker)

The nets come from circuit.py. route.py adds the tracks.
Checks: every body inside the board edge, no courtyard overlaps on a side, and front part + board + back part
within the depth of the slim arm.
"""
import json
import os
import sys
import pcbnew
sys.path.insert(0, os.getcwd())              # parts.py and circuit.py come from the folder this is run in
from parts import *
import circuit as C

mm = pcbnew.FromMM
OFF = 50.0                                   # board origin on the sheet
bw, bh, bt = BOARD
board = pcbnew.BOARD()
board.SetCopperLayerCount(8)
board.GetDesignSettings().SetBoardThickness(mm(bt))


nets = {}


def net(name):
    if name not in nets:
        nets[name] = pcbnew.NETINFO_ITEM(board, name)
        board.Add(nets[name])
    return nets[name]


def shape(owner, layer, x0, y0, x1, y1, w):
    s = pcbnew.PCB_SHAPE(owner, pcbnew.SHAPE_T_RECT)
    s.SetStart(pcbnew.VECTOR2I(mm(x0), mm(y0)))
    s.SetEnd(pcbnew.VECTOR2I(mm(x1), mm(y1)))
    s.SetLayer(layer)
    s.SetWidth(mm(w))
    owner.Add(s)
    return s


outline = [(0, 0), (bw, 0), (bw, bh), (0, bh)]
boxes = []                                   # (ref, side, courtyard, body, height)
if NOTCH:
    (nx0, nx1, ny, nh), = NOTCH.values()
    outline[3:3] = [(nx1, bh), (nx1, ny), (nx0, ny), (nx0, bh)]
    notch = [nx0 - 0.3, ny, nx1 + 0.3, bh + 0.3]
    boxes.append(("J3 notch", "F", notch, notch, nh))
for (x0, y0), (x1, y1) in zip(outline, outline[1:] + outline[:1]):
    s = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_SEGMENT)
    s.SetStart(pcbnew.VECTOR2I(mm(OFF + x0), mm(OFF + y0)))
    s.SetEnd(pcbnew.VECTOR2I(mm(OFF + x1), mm(OFF + y1)))
    s.SetLayer(pcbnew.Edge_Cuts)
    s.SetWidth(mm(0.1))
    board.Add(s)


def rect(bb):
    return [round(v / 1e6 - OFF, 3) for v in (bb.GetLeft(), bb.GetTop(), bb.GetRight(), bb.GetBottom())]


def pad(f, number, x, y, w, h):
    p = pcbnew.PAD(f)
    p.SetNumber(str(number))
    p.SetAttribute(pcbnew.PAD_ATTRIB_SMD)
    p.SetShape(pcbnew.PAD_SHAPE_RECTANGLE)
    p.SetSize(pcbnew.VECTOR2I(mm(w), mm(h)))
    p.SetLayerSet(pcbnew.PAD.SMDMask())
    f.Add(p)
    p.SetFPRelativePosition(pcbnew.VECTOR2I(mm(x), mm(y)))
    return p


def modem_pads(f):
    """Quectel EG800Q hardware design V1.1, figures 2 (pin map) and 37 (recommended footprint), top view."""
    col = lambda pins, x, y0, step, w, h: [pad(f, n, x, y0 + i * step, w, h) for i, n in enumerate(pins)]
    row = lambda pins, y, x0, step, w, h: [pad(f, n, x0 + i * step, y, w, h) for i, n in enumerate(pins)]
    col(range(1, 14), -7.1, -6.6, 1.1, 1.0, 0.6)
    col(range(35, 22, -1), 7.1, -6.6, 1.1, 1.0, 0.6)
    row([98, 44, 43, 42, 41, 40, 39, 38, 37, 36, 97], -8.05, -5.5, 1.1, 0.6, 1.0)
    row([95, *range(14, 23), 96], 8.05, -5.5, 1.1, 0.6, 1.0)
    col([99, *range(45, 54), 100], -5.0, -6.0, 1.2, 1.0, 0.7)
    col([104, *range(67, 58, -1), 103], 5.0, -6.0, 1.2, 1.0, 0.7)
    row([106, 72, 71, 70, 69, 68, 105], -5.95, -3.6, 1.2, 0.7, 1.0)
    row([101, 54, 55, 56, 57, 58, 102], 5.95, -3.6, 1.2, 0.7, 1.0)
    col(range(73, 81), -3.2, -4.2, 1.2, 1.0, 0.7)
    col(range(88, 80, -1), 3.2, -4.2, 1.2, 1.0, 0.7)
    row([107, 108, 109], 4.15, -1.2, 1.2, 0.7, 1.0)
    for i, n in enumerate(range(89, 95)):
        pad(f, n, -0.9 + 1.8 * (i % 2), -1.8 + 1.8 * (i // 2), 1.3, 1.3)


def bridge_pads(f):
    """Toshiba TC358746AXBG: 9 x 9 balls, 0.4 mm apart, the middle 3 x 3 empty. The outer ring leaves on the surface.
    The balls behind it get a filled via in the pad, because a 0.4 mm grid has no room for a via beside it."""
    for i, row in enumerate("ABCDEFGHJ"):
        for n in range(1, 10):
            if 4 <= n <= 6 and row in "DEF":
                continue
            p = pad(f, row + str(n), (n - 5) * 0.4, (i - 4) * 0.4, 0.25, 0.25)
            p.SetShape(pcbnew.PAD_SHAPE_CIRCLE)
            if not MICRO and row not in "AJ" and n not in (1, 9):
                p.SetAttribute(pcbnew.PAD_ATTRIB_PTH)
                p.SetSize(pcbnew.VECTOR2I(mm(0.3), mm(0.3)))
                p.SetDrillSize(pcbnew.VECTOR2I(mm(0.1), mm(0.1)))
                p.SetLayerSet(pcbnew.LSET.AllCuMask())


def own(name):
    f = pcbnew.FOOTPRINT(board)
    f.SetFPID(pcbnew.LIB_ID("Aurora", name.replace(" ", "_")))
    f.SetAttributes(pcbnew.FP_SMD)
    if name == "modem":
        modem_pads(f)
    elif name == "camera bridge":
        bridge_pads(f)
    elif name == "test pad":
        pad(f, 1, 0, 0, 0.7, 0.7)
        f.Pads()[0].SetShape(pcbnew.PAD_SHAPE_CIRCLE)
    else:
        pad(f, 1, -0.95, 0, 1.4, 1.6)
        pad(f, 2, 0.95, 0, 1.4, 1.6)
    return f


removed = []


def make(ref, lib, fp, height, side, x, y, rot, value, outline=None, pins=None):
    f = own(fp) if lib == "own" else pcbnew.FootprintLoad(L + lib + ".pretty", fp)
    f.SetReference(ref)
    f.SetValue(value)
    f.Reference().SetVisible(False)
    f.Value().SetVisible(False)
    for g in list(f.GraphicalItems()):       # the board outline is drawn once, above
        if g.GetLayer() == pcbnew.Edge_Cuts or outline:
            f.Remove(g)
            removed.append(g)                # KiCad crashes if Python cleans these up
    if outline:
        bx, by, m = outline
        shape(f, pcbnew.F_Fab, -bx / 2, -by / 2, bx / 2, by / 2, 0.1)
        shape(f, pcbnew.F_CrtYd, -bx / 2 - m, -by / 2 - m, bx / 2 + m, by / 2 + m, 0.05)
    if ref == "U4":                          # unconnected balls between the used ones get no pad, so tracks can pass
        for p in list(f.Pads()):
            if p.GetNumber() not in pins and int(p.GetNumber()[1:]) < 11:
                f.Remove(p)
    board.Add(f)
    f.SetPosition(pcbnew.VECTOR2I(mm(OFF + x), mm(OFF + y)))
    f.SetOrientationDegrees(rot)
    if side == "B":
        f.Flip(f.GetPosition(), pcbnew.FLIP_DIRECTION_LEFT_RIGHT)
    if ref in C.ROWS:                        # signal pads by position: left column, then right column, top to bottom
        rows = C.ROWS[ref]
        lying = rot % 180 == 0               # a lying connector has a top and a bottom row instead
        at = lambda p: (p.GetPosition().y, p.GetPosition().x) if lying else (p.GetPosition().x, p.GetPosition().y)
        middle = f.GetPosition().y if lying else f.GetPosition().x
        ps = sorted((p for p in f.Pads() if p.GetNumber().isdigit()), key=lambda p: (at(p)[0] > middle, at(p)[1]))
        assert len(ps) == len(rows[0]) + len(rows[1]), (ref, len(ps))
        pins = {p.GetNumber(): n for p, n in zip(ps, rows[0] + rows[1])}
        pins["MP"] = "GND"
    found = set()
    for p in f.Pads():
        n = (pins or {}).get(p.GetNumber())
        if n == "NC":                        # left open on purpose
            found.add(p.GetNumber())
        elif n:
            p.SetNet(net(n))
            found.add(p.GetNumber())
    lost = set(pins or {}) - found - {"MP"}
    assert not lost, (ref, "pins without a pad", lost)
    f.BuildCourtyardCaches()
    cy = rect(f.GetCourtyard(pcbnew.F_CrtYd if side == "F" else pcbnew.B_CrtYd).BBox())
    fab = pcbnew.F_Fab if side == "F" else pcbnew.B_Fab
    bb = None
    for g in f.GraphicalItems():
        if g.GetLayer() == fab and isinstance(g, pcbnew.PCB_SHAPE):
            b = rect(g.GetBoundingBox())
            bb = b if bb is None else [min(bb[0], b[0]), min(bb[1], b[1]), max(bb[2], b[2]), max(bb[3], b[3])]
    for p in f.Pads():
        where["%s.%s" % (ref, p.GetNumber())] = [v / 1e6 - OFF for v in (p.GetPosition().x, p.GetPosition().y)]
    return f, cy, bb


where = {}                                   # pin -> position on the board


def hit(a, b, gap=0.0):
    return a[0] < b[2] - gap and b[0] < a[2] - gap and a[1] < b[3] - gap and b[1] < a[3] - gap


placed = {}                                  # real courtyard outlines, for parts that are not rectangles
for ref, (lib, fp, h, side, x, y, rot, what) in PARTS.items():
    f, cy, body = make(ref, lib, fp, h, side, x, y, rot, what, OUTLINE.get(ref), C.NETS.get(ref))
    boxes.append((ref, side, cy, body, h))
    placed[ref] = f.GetCourtyard(pcbnew.F_CrtYd if side == "F" else pcbnew.B_CrtYd)
    for p in f.Pads():                       # legs that go through the board need room on the other side too
        if p.GetDrillSize().x:
            r = rect(p.GetBoundingBox())
            r = [r[0] - 0.15, r[1] - 0.15, r[2] + 0.15, r[3] + 0.15]
            boxes.append((ref + " leg", "F" if side == "B" else "B", r, r, 0.4))

# small parts and test pads: the nearest free spot to the pin they serve
SIZE = {"0201": ("Capacitor_SMD", "C_0201_0603Metric", 0.35, (1.35, 0.7)), "0402": ("Capacitor_SMD", "C_0402_1005Metric", 0.55, (1.9, 1.0)), "1206": ("Capacitor_SMD", "C_1206_3216Metric", 1.6, (4.7, 2.4)),
        "test": ("own", "test pad", 0.0, (0.9, 0.9))}
for kind, room in ROOM.items():               # parts.py may pack them closer than the library's outlines
    SIZE[kind] = (*SIZE[kind][:3], room)
jobs = [(v, s, {"1": a, "2": b}, near, side) for v, s, a, b, near, side in C.SMALL] + [("test point " + n, "test", {"1": n}, near, "B") for n, near in C.TEST.items()]
jobs.sort(key=lambda j: j[1] != "1206")       # the big ones first
missing = []
count = {}
far = []
for value, kind, pins, near, side in jobs:
    lib, fp, h, size = SIZE[kind]
    cx, cyy = map(float, near[1:].split(",")) if near[0] == "@" else where[near]
    best = None
    for xi in range(5, int(bw * 10) - 4):
        for yi in range(5, int(bh * 10) - 4):
            x, y = xi / 10, yi / 10
            d = abs(x - cx) + abs(y - cyy)
            if d > REACH or (best and d >= best[0]):
                continue
            for rot in (0, 90):
                w, hh = size if rot == 0 else size[::-1]
                box = [x - w / 2, y - hh / 2, x + w / 2, y + hh / 2]
                if box[0] < 0.4 or box[1] < 0.4 or box[2] > bw - 0.4 or box[3] > bh - 0.4:
                    continue
                face = [s for s in side if not any(b[1] == s and hit(box, b[2]) for b in boxes)]      # "FB": either side
                if not face:
                    continue
                best = (d, x, y, rot, box, face[0])
                break
    if not best:
        missing.append(value + " at " + near)
        continue
    d, x, y, rot, box, side = best
    pre = "TP" if kind == "test" else "R" if value[-1] in "kR" else "C"
    count[pre] = count.get(pre, 0) + 1
    ref = pre + str(count[pre])
    _, cy, body = make(ref, lib, fp, h, side, x, y, rot, value, (0.7, 0.7, 0.1) if kind == "test" else TIGHT.get(kind), pins)
    boxes.append((ref, side, box, body, h))
    if d > 5:
        far.append("%s (%s) is %.1f mm from %s" % (ref, value, d, near))
print("small parts further than 5 mm from their pin:", far)

problems = ["no room for " + m for m in missing]
for i, a in enumerate(boxes):
    b = a[3]
    if not a[0].startswith("J3") and not a[0].startswith("SW") and (b[0] < 0 or b[1] < 0 or b[2] > bw or b[3] > bh):
        problems.append("%s reaches over the board edge: %s" % (a[0], b))
    for c in boxes[i + 1:]:
        if a[1] == c[1] and a[0] != c[0] and hit(a[2], c[2], 0.01) and not (a[0][:2] == "J3" == c[0][:2]):
            if a[0] in placed and c[0] in placed and not placed[a[0]].Collide(placed[c[0]], 0):
                continue
            problems.append("%s and %s overlap" % (a[0], c[0]))
# The board is flat, so what counts is the tallest part on each side, wherever they are.
tall = {s: max((b[4], b[0]) for b in boxes if b[1] == s) for s in "FB"}
depth = round(tall["F"][0] + bt + tall["B"][0], 2)
if NAME != "aurora-glasses-main":
    problems += ["%s is too tall for side %s" % (t[1], s) for s, t in tall.items() if t[0] > MAX_HEIGHT[s]]
elif depth > ARM_DEPTH - MIN_AIR:
    problems.append("%.2f mm thick with parts: too much for the arm" % depth)
used = {s: sum((b[2][2] - b[2][0]) * (b[2][3] - b[2][1]) for b in boxes if b[1] == s) / (bw * bh) for s in "FB"}

board.Save(NAME + ".kicad_pcb")
json.dump(dict(board=BOARD, boxes=boxes, tall=tall, depth=depth, used=used, problems=problems), open("placement.json", "w"), indent=1)
print("parts %d, area used: outer side %.0f %%, head side %.0f %%" % (sum(' ' not in b[0] for b in boxes), used["F"] * 100, used["B"] * 100))
print("%.1f mm thick with parts (tallest: %s outside, %s on the head side)" % (depth, tall["F"][1], tall["B"][1]))
print("PROBLEMS:" if problems else "FITS: nothing overlaps, nothing over the edge, depth OK")
for p in problems:
    print("  -", p)
print("nets:", len(nets), " nets with one end:", C.check())
sys.exit(bool(problems))
