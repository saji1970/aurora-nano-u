"""Does a plug-in compute card fit the slim arm? Size study only: blocks in the 3D arm model, no circuit yet.

    pip install cadquery && python3 check_card.py      (prints the checks, writes card.json for draw_card.py)

Sizes marked G are our guess. The rest are from datasheets or the maker's page.
"""
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "glasses-frame"))
import frame as F                                         # noqa: E402
from arms import BOARD_U, BOARD_Y, WALL_GAP               # noqa: E402

BASE = (71.0, 17.0, 0.8)                                  # was 62 long
INSIDE = F.P["t_left"] - 2 * F.P["temple_wall"]           # 5.6 mm of depth
MATED = 1.5                                               # G: gap between base and card, as Hirose DF40
CARD = (5.4, 1.0, 27.0, 15.0)                             # x, y, length, height on the base board
BUTTON = 0.8                                              # G: Panasonic EVPAN, 1.2 mm in all, half sunk into the board's edge

# Both cards measured from the base board's face. Beacon gives 3.27 mm in all; we allow 0.23 more for the mated pair.
CARDS = {"our card": MATED + 0.8 + 1.2, "Qualcomm card": 3.27 + 0.23}
CARD_TOP = max(CARDS.values())

# Modems that are not Chinese: Trasna LEXI-R10 (16 x 16 x 2.0) and Telit LE310Q1 (18 x 15 x 2.6). Room is kept for either.
MODEMS = {"LEXI-R10": (16.0, 16.0, 2.0), "LE310Q1": (18.0, 15.0, 2.6)}
MODEM = tuple(max(m[i] for m in MODEMS.values()) for i in range(3))

# base board: name, side, x, y, length, height, thickness (F = outer wall, B = head)
BLOCKS = [
    ("compute card", "F", *CARD, CARD_TOP),
    ("front flex", "F", 0.6, 3.0, 4.2, 11.0, 1.5),
    ("USB-C, on top of the board", "F", 33.0, 8.4, 9.4, 8.6, 3.3),
    ("right-arm flex", "F", 33.0, 1.0, 9.4, 4.2, 1.5),
    ("coils, large capacitors", "F", 43.0, 1.0, 9.3, 7.0, 1.6),
    ("speaker amp, camera supply", "F", 43.0, 9.0, 9.3, 5.0, 0.9),
    ("LTE modem", "F", 52.9, 0.6, *MODEM),
    ("power chip", "B", 25.0, 6.0, 5.6, 5.6, 0.85),
    ("eSIM", "B", 17.0, 5.0, 6.6, 5.6, 0.9),
    ("gyro", "B", 12.0, 6.0, 3.4, 3.0, 0.83),
    ("card ID and power switch", "B", 6.0, 6.0, 4.0, 3.0, 0.65),
] + [(n, "B", 6.0 + 11.6 * i, 0.0, 3.5, 2.9, BUTTON) for i, n in enumerate(("power", "volume +", "volume -", "home", "back", "enter"))]

# our card, 27 x 15 mm: outer face, then the face between the two 100-pin connectors
OURS = [
    ("chip 13 x 13", "top", 0.5, 1.0, 13.0, 13.0, 1.2),
    ("eMMC 9 x 7.5", "top", 14.6, 0.8, 9.0, 7.5, 0.8),
    ("camera bridge 4.5 x 4.5", "top", 14.6, 9.4, 4.5, 4.5, 1.0),
    ("connector, 100 pins", "under", 2.0, 0.1, 20.8, 3.6, MATED),
    ("connector, 100 pins", "under", 2.0, 11.3, 20.8, 3.6, MATED),
    ("memory 8 x 6", "under", 0.6, 4.5, 8.0, 6.0, 1.0),
    ("memory 8 x 6", "under", 9.2, 4.5, 8.0, 6.0, 1.0),
    ("core supply, clock", "under", 18.0, 4.5, 8.0, 6.0, 1.0),
]


def overlaps(items):
    bad = []
    for i, a in enumerate(items):
        for b in items[i + 1:]:
            if a[1] == b[1] and a[2] < b[2] + b[4] and b[2] < a[2] + a[4] and a[3] < b[3] + b[5] and b[3] < a[3] + a[5]:
                bad.append((a[0], b[0]))
    return bad


# The arm's middle screw post is where the longer board ends, so it has to move back (and the old cable slot with it).
old = F.arm_layout


def longer(side, post=84.5):
    a = old(side)
    a["slot_u"] = (post - 7.0, post + 9.0)
    return a


vol = lambda a, b: a.intersect(b).val().Volume()
top = F.P["temple_top"] - F.P["temple_wall"]
wall = F.P["t_left"] - F.P["temple_wall"]
face = wall - WALL_GAP - CARD_TOP                         # outer face of the base board


def block(d0, d1, x, y, length, height):
    u, y = BOARD_U + x, BOARD_Y + y
    return F.place(F.rbox(d0, d1, u, u + length, top - y - height, top - y), 1)


def hits(layout):
    F.arm_layout = layout
    arm, lid, _ = F.temple(1)
    out = {}
    for name, side, x, y, length, height, h in [("base board", "F", 0, 0, *BASE)] + BLOCKS:
        if name == "base board":
            s = block(face - h, face, x, y, length, height)
        else:
            s = block(face, face + h, x, y, length, height) if side == "F" else block(face - BASE[2] - h, face - BASE[2], x, y, length, height)
        v = vol(s, arm) + vol(s, lid)
        if v > 0.005:
            out[name + " " + side] = round(v, 2)
    return out


if __name__ == "__main__":
    print("base board overlaps:", overlaps(BLOCKS) or "none")
    print("our card overlaps:", overlaps(OURS) or "none")
    behind = max(b[6] for b in BLOCKS if b[1] == "B")
    print("depth: card %.2f + board %.2f + back %.2f = %.2f of %.1f mm" % (CARD_TOP, BASE[2], behind, CARD_TOP + BASE[2] + behind, INSIDE))
    print("air: %.2f mm to the outer wall, %.2f mm to the lid" % (WALL_GAP, INSIDE - WALL_GAP - CARD_TOP - BASE[2] - behind))
    print("hits with the arm as it is today:", hits(old) or "none")
    print("hits with the screw post moved back:", hits(longer) or "none")
    json.dump({"base": BASE, "blocks": BLOCKS, "ours": OURS, "card": CARD, "cards": CARDS, "inside": INSIDE, "wall_gap": WALL_GAP}, open(os.path.join(HERE, "card.json"), "w"), indent=1)
