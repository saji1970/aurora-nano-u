"""Draws card.svg from card.json (python3 check_card.py first): the swappable card in the slim arm, to scale."""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
d = json.load(open(os.path.join(HERE, "card.json")))
S, X = 15.0, 60
INK, SOFT, LINE = "#1a1c20", "#555b66", "#b9bfca"
o = []


def rect(x, y, w, h, fill, stroke="none", dash=""):
    o.append('<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" rx="3" fill="%s" stroke="%s" stroke-width="1.5" %s/>' % (x, y, w, h, fill, stroke, 'stroke-dasharray="6 5"' if dash else ""))


def text(x, y, s, size=14, fill=INK, anchor="start", weight=400):
    for i, line in enumerate(s.split("|")):
        o.append('<text x="%.1f" y="%.1f" font-size="%d" fill="%s" text-anchor="%s" font-weight="%d">%s</text>' % (x, y + i * size * 1.2, size, fill, anchor, weight, line))


def face(y, side, colours, labels):
    bw, bh, _ = d["base"]
    rect(X, y, bw * S, bh * S, "#d6e7dc", "#6d9a80")
    for name, s, x, by, w, h, _ in d["blocks"]:
        if s == side:
            rect(X + x * S, y + by * S, w * S, h * S, colours.get(name, "#8a8d93"))
            lab = labels.get(name, name)
            if lab:
                n = lab.count("|") + 1
                text(X + (x + w / 2) * S, y + (by + h / 2) * S + 5 - (n - 1) * 8, lab, 13, "#fff", "middle", 600)


text(X, 48, "Swappable chip card in the slim arm, to scale", 28, weight=700)
text(X, 76, "Size study. The board grows from 62 to 71 mm. Nothing here is wired yet.", 16, SOFT)
text(X, 122, "1. Main board, outer side: the card plugs in here", 18, weight=600)
face(138, "F", {"compute card": "#2a78d6", "LTE modem": "#eb6834", "coils, large capacitors": "#1baf7a"},
     {"compute card": "chip card, 27 × 15 mm|our chip or Qualcomm", "front flex": "front|flex", "USB-C, on top of the board": "USB-C", "right-arm flex": "right-arm flex",
      "coils, large capacitors": "coils,|capacitors", "speaker amp, camera supply": "amp,|supply"})
y2 = 138 + 17 * S + 62
text(X, y2 - 16, "2. Same board, side facing the head: only flat parts, at most 0.9 mm", 18, weight=600)
face(y2, "B", {k: "#e34948" for k in ("power", "volume +", "volume -", "home", "back", "enter")} | {"power chip": "#1baf7a", "card ID and power switch": "#7a4fd0"},
     {"power": "on", "volume +": "+", "volume -": "−", "card ID and power switch": "card|ID", "power chip": "power|chip"})
y3 = y2 + 17 * S + 62
text(X, y3 - 16, "3. The two cards, both 27 × 15 mm", 18, weight=600)
for k, (title, part) in enumerate((("Ours, outer face", "top"), ("Ours, face with the plugs", "under"))):
    x0 = X + k * 340
    rect(x0, y3, 27 * 11, 15 * 11, "#d6e7dc", "#6d9a80")
    for name, p, x, y, w, h, _ in d["ours"]:
        if p == part:
            rect(x0 + x * 11, y3 + y * 11, w * 11, h * 11, "#2a78d6" if "chip" in name else "#8a8d93" if "conn" in name else "#1baf7a" if "supply" in name else "#4a3aa7")
            text(x0 + (x + w / 2) * 11, y3 + (y + h / 2) * 11 + 4, name.split(" ")[0].replace("core", "supply").strip(","), 12, "#fff", "middle", 600)
    text(x0, y3 + 15 * 11 + 22, title, 14, SOFT)
x0 = X + 680
rect(x0, y3, 27 * 11, 15 * 11, "#d6e7dc", "#6d9a80")
rect(x0 + 14 * 11, y3 + 3.8 * 11, 10.5 * 11, 8.6 * 11, "#16181d")
text(x0 + 19.2 * 11, y3 + 8 * 11, "Snapdragon W5+", 12, "#fff", "middle", 600)
rect(x0 + 4 * 11, y3 + 7 * 11, 7 * 11, 5.8 * 11, "#16181d")
text(x0, y3 + 15 * 11 + 22, "Qualcomm: Beacon W5+ module (from its photo)", 14, SOFT)
y4 = y3 + 15 * 11 + 88
text(X, y4 - 18, "4. Cut through the arm at the card: 5.2 of the 5.6 mm inside is used", 18, weight=600)
zoom, x = 80, X
for name, t, c in (("wall|1.2", 1.2, "#c4c8d0"), ("air|0.3", 0.3, "#fff"), ("card with its plugs|3.5", 3.5, "#2a78d6"), ("board|0.8", 0.8, "#6d9a80"), ("flat parts|0.9", 0.9, "#8a8d93"), ("air|0.1", 0.1, "#fff"), ("lid|1.2", 1.2, "#c4c8d0")):
    rect(x, y4, t * zoom, 70, c, LINE)
    text(x + t * zoom / 2, y4 + 92, name, 13, SOFT, "middle")
    x += t * zoom
W, H = 71 * S + 2 * X, y4 + 140
open(os.path.join(HERE, "card.svg"), "w").write('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 %d %d" font-family="Inter, Helvetica, Arial, sans-serif"><rect width="100%%" height="100%%" fill="#fff"/>%s</svg>' % (W, H, "\n".join(o)))
print(int(W), int(H))
