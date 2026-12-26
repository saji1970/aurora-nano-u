"""Put the main board, the battery cells and the speaker into the real slim arm model and measure collisions.

    pip install cadquery && python3 check_frame.py      (reads placement.json and ../glasses-frame/frame.py)

Prints the overlap in cubic millimetres with the printed arm. 0.00 means it fits. The lids are printed parts too.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "glasses-frame"))
import frame as F                                         # noqa: E402
from arms import *                                        # noqa: E402

EAR_TIP_TODAY = F.P["ear_tip_h"]
F.P["ear_tip_h"] = EAR_TIP_H                              # the one size this layout changes

d = json.load(open(os.path.join(HERE, "placement.json")))
bw, bh, bt = d["board"]
top = F.P["temple_top"] - F.P["temple_wall"]
wall_in = F.P["t_left"] - F.P["temple_wall"]              # inner face of the left arm's outer wall
vol = lambda a, b: a.intersect(b).val().Volume()


def block(side, depth0, depth1, u0, u1, y0, y1):
    """A box in the arm: depth from the face side, u along the arm from the hinge, y down from the inner top."""
    return F.place(F.rbox(depth0, depth1, u0, u1, top - y1, top - y0), side)


ok = True


def report(what, solid, side):
    global ok
    arm, lid, ear = F.temple(side)
    v = [vol(solid, arm), vol(solid, lid)]
    ok &= max(v) < 0.005
    print("%-34s with arm %.2f mm3, with lid %.2f mm3" % (what, *v))


face = wall_in - WALL_GAP - d["tall"]["F"][0]             # outer face of the board
u0, y0 = BOARD_U, BOARD_Y
report("main board", block(1, face - bt, face, u0, u0 + bw, y0, y0 + bh), 1)
arm, lid, _ = F.temple(1)
for ref, side, cy, body, h in d["boxes"]:
    if ref[0] in "CR" or ref[:2] == "TP" or " " in ref:
        continue
    y_top, y_bot = body[1], body[3]
    if ref.startswith("SW"):
        y_top = max(y_top, 0.0)                           # the plunger goes through a slot in the arm's top wall
    if ref == "J3":
        y_bot = min(y_bot, bh)                            # the socket's mouth goes through the bottom wall
    a, b = (face, face + h) if side == "F" else (face - bt - h, face - bt)
    s = block(1, a, b, u0 + body[0], u0 + body[2], y0 + y_top, y0 + y_bot)
    v = vol(s, arm) + vol(s, lid)
    ok &= v < 0.005
    if v >= 0.005:
        print("  %s hits the arm: %.2f mm3" % (ref, v))
for name, (u, y, length, height, a, b) in RIGHT.items():
    report(name + " (right arm)", block(-1, a, b, u, u + length, y, y + height), -1)
P = F.P
for tip in (EAR_TIP_TODAY, EAR_TIP_H):
    el, eh = P["ear_len"], P["ear_h"]
    outer = F.seg_poly([(-3, 0), (el, -(eh - tip) / 2 - 1), (el, -(eh + tip) / 2 - 1), (-3, -eh)], 0, P["t_left"])
    outer = outer.rotate((0, 0, 0), (1, 0, 0), -P["ear_drop_deg"]).translate((0, P["straight_len"] - 1, P["temple_top"]))
    cell = F.dummies()["cell_l"]
    out = cell.val().Volume() - vol(cell, F.place(outer, 1))
    print("ear battery with a %.0f mm ear tip: %.0f mm3 sticks out" % (tip, out))
ok &= out < 0.5
print("ALL FIT" if ok else "SOMETHING HITS")
sys.exit(not ok)
