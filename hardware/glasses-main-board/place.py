"""Place every part on a real KiCad board, check that it fits, and write the board and placement.json.

    ./run.sh python3 place.py            (KiCad 10 in Docker)

This is a PLACEMENT, not a finished board: there are no nets or tracks, because the chip has no pin map yet.
Checks: every body inside the board edge, no courtyard overlaps on a side, and front part + board + back part
within the depth of the slim arm.
"""
import json
import sys
import pcbnew
from parts import *

mm = pcbnew.FromMM
OFF = 50.0                                   # board origin on the sheet
bw, bh, bt = BOARD
board = pcbnew.BOARD()
board.SetCopperLayerCount(8)
board.GetDesignSettings().SetBoardThickness(mm(bt))


nets = {n: pcbnew.NETINFO_ITEM(board, n) for n in ("GND", "VBUS")}
for net in nets.values():
    board.Add(net)


def shape(owner, layer, x0, y0, x1, y1, w):
    s = pcbnew.PCB_SHAPE(owner, pcbnew.SHAPE_T_RECT)
    s.SetStart(pcbnew.VECTOR2I(mm(x0), mm(y0)))
    s.SetEnd(pcbnew.VECTOR2I(mm(x1), mm(y1)))
    s.SetLayer(layer)
    s.SetWidth(mm(w))
    owner.Add(s)
    return s


(nx0, nx1, ny, nh), = NOTCH.values()
outline = [(0, 0), (bw, 0), (bw, bh), (nx1, bh), (nx1, ny), (nx0, ny), (nx0, bh), (0, bh)]
for (x0, y0), (x1, y1) in zip(outline, outline[1:] + outline[:1]):
    s = pcbnew.PCB_SHAPE(board, pcbnew.SHAPE_T_SEGMENT)
    s.SetStart(pcbnew.VECTOR2I(mm(OFF + x0), mm(OFF + y0)))
    s.SetEnd(pcbnew.VECTOR2I(mm(OFF + x1), mm(OFF + y1)))
    s.SetLayer(pcbnew.Edge_Cuts)
    s.SetWidth(mm(0.1))
    board.Add(s)
notch = [nx0 - 0.3, ny, nx1 + 0.3, bh + 0.3]
boxes = [("J3 notch", "F", notch, notch, nh)]          # (ref, side, courtyard, body, height)


def rect(bb):
    return [round(v / 1e6 - OFF, 3) for v in (bb.GetLeft(), bb.GetTop(), bb.GetRight(), bb.GetBottom())]


def make(ref, lib, fp, height, side, x, y, rot, value):
    if lib:
        f = pcbnew.FootprintLoad(L + lib + ".pretty", fp)
    else:
        f = pcbnew.FOOTPRINT(board)
        bx, by, m = fp
        f.SetFPID(pcbnew.LIB_ID("Aurora", "Outline_%gx%gmm" % (bx, by)))
        shape(f, pcbnew.F_Fab, -bx / 2, -by / 2, bx / 2, by / 2, 0.1)
        shape(f, pcbnew.F_SilkS, -bx / 2, -by / 2, bx / 2, by / 2, 0.12)
        shape(f, pcbnew.F_CrtYd, -bx / 2 - m, -by / 2 - m, bx / 2 + m, by / 2 + m, 0.05)
    for g in list(f.GraphicalItems()):       # the board outline is drawn once, above
        if g.GetLayer() == pcbnew.Edge_Cuts:
            f.Remove(g)
    f.SetReference(ref)
    f.SetValue(value)
    f.Reference().SetVisible(False)
    f.Value().SetVisible(False)
    board.Add(f)
    f.SetPosition(pcbnew.VECTOR2I(mm(OFF + x), mm(OFF + y)))
    f.SetOrientationDegrees(rot)
    if side == "B":
        f.Flip(f.GetPosition(), pcbnew.FLIP_DIRECTION_LEFT_RIGHT)
    f.BuildCourtyardCaches()
    cy = rect(f.GetCourtyard(pcbnew.F_CrtYd if side == "F" else pcbnew.B_CrtYd).BBox())
    fab = pcbnew.F_Fab if side == "F" else pcbnew.B_Fab
    bb = None
    for g in f.GraphicalItems():
        if g.GetLayer() == fab and isinstance(g, pcbnew.PCB_SHAPE):
            b = rect(g.GetBoundingBox())
            bb = b if bb is None else [min(bb[0], b[0]), min(bb[1], b[1]), max(bb[2], b[2]), max(bb[3], b[3])]
    return f, cy, bb


def hit(a, b, gap=0.0):
    return a[0] < b[2] - gap and b[0] < a[2] - gap and a[1] < b[3] - gap and b[1] < a[3] - gap


placed = {}                                  # real courtyard outlines, for parts that are not rectangles
for ref, (lib, fp, h, side, x, y, rot, what) in PARTS.items():
    f, cy, body = make(ref, lib, fp, h, side, x, y, rot, what)
    boxes.append((ref, side, cy, body, h))
    placed[ref] = f.GetCourtyard(pcbnew.F_CrtYd if side == "F" else pcbnew.B_CrtYd)
    for p in f.Pads():
        if ref == "J3" and p.GetNumber()[1:] in ("1", "4", "9", "12"):      # the socket's shared pads
            p.SetNet(nets["GND" if p.GetNumber()[1:] in ("1", "12") else "VBUS"])
    for p in f.Pads():                       # legs that go through the board need room on the other side too
        if p.GetDrillSize().x:
            r = rect(p.GetBoundingBox())
            r = [r[0] - 0.15, r[1] - 0.15, r[2] + 0.15, r[3] + 0.15]
            boxes.append((ref + " leg", "F" if side == "B" else "B", r, r, 0.4))

# small parts: nearest free spot to the part they serve
missing = []
n = 0
for jobs, (lib, fp, h), size, pre in ((BULK, BULK_FP, (4.7, 2.4), "CB"), (SMALL, SMALL_FP, (1.9, 1.0), "C")):
    for near, side, count in jobs:
        c = next(b for b in boxes if b[0] == near)[2]
        cx, cyy = (c[0] + c[2]) / 2, (c[1] + c[3]) / 2
        spots = sorted(((abs(x / 10 - cx) + abs(y / 10 - cyy), x / 10, y / 10, r)
                        for x in range(5, int(bw * 10) - 4, 3) for y in range(5, int(bh * 10) - 4, 3) for r in (0, 90)))
        for _ in range(count):
            for d, x, y, r in spots:
                w, hh = size if r == 0 else size[::-1]
                box = [x - w / 2, y - hh / 2, x + w / 2, y + hh / 2]
                if box[0] < 0.4 or box[1] < 0.4 or box[2] > bw - 0.4 or box[3] > bh - 0.4 or d > 14:
                    continue
                if any(b[1] == side and hit(box, b[2]) for b in boxes):
                    continue
                n += 1
                _, cy, body = make("%s%d" % (pre, n), lib, fp, h, side, x, y, r, "for " + near)
                boxes.append(("%s%d" % (pre, n), side, cy, body, h))
                break
            else:
                missing.append(near)

problems = ["no room for a small part near " + m for m in missing]
for i, a in enumerate(boxes):
    b = a[3]
    if not a[0].startswith("J3") and not a[0].startswith("SW") and (b[0] < 0 or b[1] < 0 or b[2] > bw or b[3] > bh):
        problems.append("%s reaches over the board edge: %s" % (a[0], b))
    for c in boxes[i + 1:]:
        if a[1] == c[1] and hit(a[2], c[2], 0.01) and not (a[0][:2] == "J3" == c[0][:2]):
            if a[0] in placed and c[0] in placed and not placed[a[0]].Collide(placed[c[0]], 0):
                continue
            problems.append("%s and %s overlap" % (a[0], c[0]))
# The board is flat, so what counts is the tallest part on each side, wherever they are.
tall = {s: max((b[4], b[0]) for b in boxes if b[1] == s) for s in "FB"}
depth = round(tall["F"][0] + bt + tall["B"][0], 2)
if depth > ARM_DEPTH - MIN_AIR:
    problems.append("%.2f mm thick with parts: too much for the arm" % depth)
used = {s: sum((b[2][2] - b[2][0]) * (b[2][3] - b[2][1]) for b in boxes if b[1] == s) / (bw * bh) for s in "FB"}

board.Save("aurora-glasses-main.kicad_pcb")
json.dump(dict(board=BOARD, boxes=boxes, tall=tall, depth=depth, used=used, problems=problems), open("placement.json", "w"), indent=1)
print("parts %d, area used: outer side %.0f %%, head side %.0f %%" % (sum(' ' not in b[0] for b in boxes), used["F"] * 100, used["B"] * 100))
print("%.1f mm thick with parts (tallest: %s outside, %s on the head side); the slim arm has %.1f mm" % (depth, tall["F"][1], tall["B"][1], ARM_DEPTH))
print("PROBLEMS:" if problems else "FITS: nothing overlaps, nothing over the edge, depth OK")
for p in problems:
    print("  -", p)
sys.exit(bool(problems))
