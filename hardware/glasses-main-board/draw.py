"""Draw the whole layout to scale: python3 draw.py  ->  layout.svg (reads placement.json)."""
import json
import math
import os
from arms import *
from parts import COLOUR

HERE = os.path.dirname(os.path.abspath(__file__))
d = json.load(open(os.path.join(HERE, "placement.json")))
bw, bh, bt = d["board"]
S = 8.6                                             # pixels per millimetre
W, H = 1560, 1475
INK, SOFT, LINE = "#1d1f23", "#5c616b", "#b9bdc6"
CASE, PCB, CELL = "#eceef2", "#d5e6dc", "#f0b429"
o = []
add = o.append


def text(x, y, s, size=15, fill=INK, anchor="start", weight=400):
    add('<text x="%.1f" y="%.1f" font-size="%g" fill="%s" text-anchor="%s" font-weight="%d">%s</text>' % (x, y, size, fill, anchor, weight, s))


def rect(x, y, w, h, fill, stroke="none", r=2, sw=1.2, extra=""):
    add('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="%g" fill="%s" stroke="%s" stroke-width="%g" %s/>' % (x, y, w, h, r, fill, stroke, sw, extra))


def poly(pts, fill, stroke):
    add('<polygon points="%s" fill="%s" stroke="%s" stroke-width="1.6" stroke-linejoin="round"/>' % (" ".join("%.1f,%.1f" % p for p in pts), fill, stroke))


class Arm:
    """u from the hinge, v down from the top of the arm; flip = hinge on the right."""
    def __init__(self, x, y, flip=False):
        self.x, self.y, self.f = x, y, flip

    def p(self, u, v):
        return (self.x + (-u if self.f else u) * S, self.y + v * S)

    def rect(self, u, v, w, h, fill, **k):
        a, b = self.p(u, v), self.p(u + w, v + h)
        rect(min(a[0], b[0]), a[1], w * S, h * S, fill, **k)

    def outline(self):
        t = math.radians(22)
        ear = [(-3, 0), (60, 1), (60, 15), (-3, 14)]
        e = [(105 + a * math.cos(t) - b * math.sin(t), a * math.sin(t) + b * math.cos(t)) for a, b in ear]
        poly([self.p(*q) for q in e], CASE, LINE)
        poly([self.p(*q) for q in [(-2, 0), (106, 0), (106, 15), (92, 15), (84, 20), (0, 20), (-2, 18)]], CASE, LINE)
        cell = [(10.3, 1.8), (55.3, 1.8), (55.3, 11.8), (10.3, 11.8)]
        c = [(105 + a * math.cos(t) - b * math.sin(t), a * math.sin(t) + b * math.cos(t)) for a, b in cell]
        poly([self.p(*q) for q in c], CELL, "#a87a0c")
        m = self.p(105 + 32.8 * math.cos(t) - 6.8 * math.sin(t), 32.8 * math.sin(t) + 6.8 * math.cos(t))
        add('<g transform="translate(%.1f %.1f) rotate(%d)">' % (m[0], m[1], -22 if self.f else 22))
        text(0, 5, "battery, about 180 mAh", 14, INK, "middle", 600)
        add("</g>")


NAMES = {"U1": ["Our RISC-V", "chip, 13 × 13", "(assumed)"], "U2": ["memory"], "U3": ["memory"], "U4": ["storage", "eMMC"], "U5": ["LTE modem", "17.7 × 15.8 mm"],
         "U8": ["power"], "U10": ["eSIM"], "J3": ["USB-C"]}
BUTTON = {"SW1": "power", "SW2": "volume +", "SW3": "volume −", "SW4": "home", "SW5": "back", "SW6": "enter"}


def board(arm, side):
    u0, v0 = BOARD_U, 1.2 + BOARD_Y
    arm.rect(u0, v0, bw, bh, PCB, stroke="#5d8f74")
    for ref, s, cy, b, h in d["boxes"]:
        if s != side or " leg" in ref:
            continue
        name = ref.split()[0]
        if ref == "J3 notch":
            b = [22.6, 9.3, 31.4, 18.2]
        fill = COLOUR.get(name, "#b98a63" if name[0] in "CR" else "#c9a24a" if name[:2] == "TP" else "#8a8d93")
        if name.startswith("SW"):
            fill = "#e34948"
        arm.rect(u0 + b[0], v0 + b[1], b[2] - b[0], b[3] - b[1], fill, r=1.5)
        lines = NAMES.get(name, [])
        cx, cyy = arm.p(u0 + (b[0] + b[2]) / 2, v0 + (b[1] + b[3]) / 2)
        size = 15 if (b[2] - b[0]) > 11 else 12.5
        for i, l in enumerate(lines):
            text(cx, cyy + 5 + (i - (len(lines) - 1) / 2) * (size + 3), l, size, "#fff", "middle", 600)
        if name in BUTTON:
            add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s"/>' % (cx, arm.p(0, -0.4)[1], cx, arm.p(0, -1.6)[1], "#e34948"))
            text(cx, arm.p(0, -2.2)[1], BUTTON[name], 14, INK, "middle", 600)


add('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" font-family="Inter, Helvetica, Arial, sans-serif">' % (W, H, W, H))
rect(0, 0, W, H, "#ffffff", r=0)
text(40, 48, "Aurora glasses: everything placed in the slim frame, to scale", 26, weight=700)
text(40, 76, "Arms 8 mm thick and 20 mm tall. The main board is 62 × 17 mm. Sizes come from datasheets, except our chip’s package, the speaker, the camera and the projector’s outline, which are estimates.", 15, SOFT)

y = 128
text(40, y, "1. Left arm, outer side of the board", 18, weight=700)
a = Arm(60, y + 18)
a.outline()
board(a, "F")

y = 440
text(40, y, "2. Left arm, side of the board that faces the head (drawn as if you could see through it)", 18, weight=700)
b = Arm(60, y + 52)
b.outline()
board(b, "B")

y = 790
text(40, y, "3. Right arm, from outside", 18, weight=700)
r = Arm(W - 60, y + 18, flip=True)
r.outline()


def right(name, fill, stroke, lines, dv=0, **k):
    u, v, w, h, _, _ = RIGHT[name]
    r.rect(u, 1.2 + v, w, h, fill, stroke=stroke, **k)
    cx, cy = r.p(u + w / 2, 1.2 + v + h / 2 + dv)
    for i, l in enumerate(lines):
        text(cx, cy + 5 + (i - (len(lines) - 1) / 2) * 17, l, 14, INK, "middle", 600)


right("battery cell, 280 mAh", CELL, "#a87a0c", ["battery, 280 mAh"], -5.6)
right("speaker", "#c9ccd4", "#7c818c", ["speaker"], -5)
add('<g fill-opacity="0.35">')
right("touchpad, sensing area", "#2a78d6", "#2a78d6", [], extra='stroke-dasharray="6 4"')
add("</g>")
right("touchpad, controller end", "#9cc3f0", "#2a78d6", ["touch", "controller"])
p = r.p(30, 1.2 + 5.3 + 6)
text(p[0], p[1] + 5, "touchpad, 55 × 12 mm, just under the outer wall", 14, INK, "middle", 600)

# ---- front
y = 1160
text(40, y, "4. Front, as seen by someone facing you", 18, weight=700)
fs = 5.0
fx, fy = 40 + 76 * fs, y + 24
P = lambda x, z: (fx + x * fs, fy + (48 - z) * fs)


def frect(x0, x1, z0, z1, fill, stroke="none", rr=4, **k):
    q = P(x0, z1)
    rect(q[0], q[1], (x1 - x0) * fs, (z1 - z0) * fs, fill, stroke, rr, **k)


frect(-76, 76, 34, 48, CASE, LINE, 26)
for sx in (-1, 1):
    frect(sx * 34 - 33, sx * 34 + 33, 2, 48, CASE, LINE, 60)
frect(-74, 74, 35, 47, CASE)
for sx in (-1, 1):
    frect(sx * 31.5 - 19, sx * 31.5 + 19, 8, 34, "#ffffff", LINE, 28)
frect(24, 38, 15, 26, "#cfeeda", "#1baf7a", 6)
q = P(31, 20.5)
text(q[0], q[1] - 3, "picture", 13, "#0b6b48", "middle", 600)
text(q[0], q[1] + 13, "in the lens", 13, "#0b6b48", "middle", 600)
frect(46, 54, 37, 43, "#1baf7a", rr=2)
frect(59.75, 68.25, 34.75, 43.25, "#2a78d6", rr=3)
c = P(64, 39)
add('<circle cx="%.1f" cy="%.1f" r="13" fill="#143a68"/>' % c)
c = P(64, 29.5)
add('<circle cx="%.1f" cy="%.1f" r="6" fill="#e34948"/>' % c)
lx = P(76, 0)[0] + 36
for (px, pz), ly, s in (((50, 43), -6, "microLED projector (JBD, 0.15 cm³), shines into the lens"), ((68.3, 39), 40, "camera, 8.5 × 8.5 mm"), ((65.4, 29.5), 92, "privacy light, on whenever the camera is on")):
    q = P(px, pz)
    yy = fy + ly
    if ly < 0:
        add('<polyline points="%.1f,%.1f %.1f,%.1f %.1f,%.1f" fill="none" stroke="%s"/>' % (q[0], q[1], q[0], yy, lx - 8, yy, SOFT))
    else:
        add('<line x1="%.1f" y1="%.1f" x2="%.1f" y2="%.1f" stroke="%s"/>' % (q[0], q[1], lx - 8, yy, SOFT))
    text(lx, yy + 5, s, 15, weight=600)

# ---- section
gx, gy, g = lx, fy + 168, 20.0
text(gx, gy - 14, "Left arm, cut through (thickness)", 15, weight=700)
f, bk = d["tall"]["F"][0], d["tall"]["B"][0]
layers = [(1.2, "#c3c7d0", "wall 1.2"), (WALL_GAP, "#fff", ""), (f, "#eb6834", "modem %.1f" % f), (bt, "#5d8f74", ""), (bk, "#b98a63", "parts %.1f" % bk),
          (5.6 - WALL_GAP - f - bt - bk, "#fff", ""), (1.2, "#c3c7d0", "lid 1.2")]
x = gx
for t, col, lab in layers:
    rect(x, gy, t * g, 52, col, LINE, 0, .8)
    if lab:
        low = lab[:5] in ("modem", "lid 1")
        text(x + t * g / 2, gy + (88 if low else 70), lab, 13, SOFT, "middle")
    x += t * g
text(x + 16, gy + 22, "8 mm in all. Parts and board take", 14, SOFT)
text(x + 16, gy + 42, "%.1f of the 5.6 mm inside." % d["depth"], 14, SOFT)
text(b.p(75, 0)[0], b.p(0, 6)[1], "Right of the eSIM: gyro.", 14, SOFT)
text(b.p(75, 0)[0], b.p(0, 8.2)[1], "Speaker amp: left end, by the flex.", 14, SOFT)
add("</svg>")
open(os.path.join(HERE, "layout.svg"), "w").write("\n".join(o))
