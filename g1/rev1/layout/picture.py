#!/usr/bin/env python3
"""picture.py PLACES OUT.png: picture of the layout, coloured by block (PLACES from places.tcl)."""
import re, sys
from PIL import Image, ImageDraw, ImageFont

GROUPS = [("CPU core", "#4C8DF6"), ("Caches", "#9BC1FF"), ("Small NPU", "#F6CB8A"), ("Image block", "#3FB68B"), ("USB", "#D96BB0"),
          ("Display, camera, storage, RAM port, sound, rest", "#8C94A3"),
          ("Pads", "#C9B458"), ("AI engine NPU2", "#F2A33A")]
def group(n):
    if re.search(r"^(pad|pwr|bond|cor|fil)", n, re.I): return 6
    n = n.removeprefix("u_soc/")
    if n.startswith("u_npu2/"): return 7
    if "cache_subsystem" in n: return 1
    for i, k in ((0, "u_cpu/"), (2, "u_npu/"), (3, "u_image/"), (4, "u_usb/")):
        if n.startswith(k): return i
    return 5

rows = [l.rstrip("\n").split("\t") for l in open(sys.argv[1])]
W, M, K = 1800, 60, 330
die = int(rows[0][3]); s = W / die
im = Image.new("RGB", (W + 2 * M, W + 2 * M + K), "white"); d = ImageDraw.Draw(im)
def font(z): return ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf", z)
d.rectangle((M, M, M + W, M + W), fill="#14171D")
area = [0] * len(GROUPS); blocks = []
for n, x0, y0, x1, y1, ram in rows[1:]:
    x0, y0, x1, y1 = map(int, (x0, y0, x1, y1)); g = group(n); area[g] += (x1 - x0) * (y1 - y0) / 1e12
    box = (M + x0 * s, M + W - y1 * s, M + x1 * s, M + W - y0 * s)
    if ram == "1": blocks.append((box, g))
    else: d.rectangle(box, fill=GROUPS[g][1])
for box, g in blocks: d.rectangle(box, fill=GROUPS[g][1], outline="#14171D", width=3)
y = M + W + 30
for i, (name, c) in enumerate(GROUPS):
    x = M + (i % 2) * 760; yy = y + (i // 2) * 62
    d.rectangle((x, yy + 4, x + 34, yy + 38), fill=c); d.text((x + 50, yy), f"{name}, {area[i]:.1f} mm²", fill="#14171D", font=font(32))
d.text((M, y + 3 * 62 + 14), f"Square of {die / 1e6:.2f} mm. Large rectangles: ready-made memory blocks. Dark: free space for wires.", fill="#4A5160", font=font(30))
im.save(sys.argv[2])
