#!/usr/bin/env python3
"""blocks.py CELLS OUT.png [WIDTH]: picture of the layout with every cell in the colour of its block, and the area of
each block, from the list that layout7/blocks.tcl writes. Memories are drawn lighter with an edge."""
import re, sys
from PIL import Image, ImageDraw, ImageFont
BLOCKS = [("Processor (CVA6)", r"u_cpu", "#4e79a7"), ("AI engine NPU2", r"u_npu2", "#e15759"), ("First AI engine", r"u_npu\b", "#f28e2b"),
          ("Camera and image", r"u_(image|camera|jpeg)", "#59a14f"), ("USB and eMMC", r"u_(usb|emmc)", "#b07aa1"), ("RAM controller", r"g_ram", "#edc948"),
          ("Secure boot", r"u_secure", "#76b7b2"), ("Display", r"u_(display|panel)", "#a5754f"), ("Everything else", r"", "#9c9c9c")]
rows = [l.rstrip("\n").split("\t") for l in open(sys.argv[1])]
W = int(sys.argv[3]) if len(sys.argv) > 3 else 2000
dw, dh = float(rows[0][4]), float(rows[0][5]); s = W / dw; H = int(dh * s); legend = W // 3
im = Image.new("RGB", (W + legend, H), "#15171c"); d = ImageDraw.Draw(im); area = {}
def mix(c, t): return tuple(int(int(c[k:k+2], 16) * (1 - t) + 255 * t) for k in (1, 3, 5))
for name, master, x, y, w, h in sorted(rows[1:], key=lambda r: r[1].startswith("aurora7")):
    x, y, w, h = float(x), float(y), float(w), float(h)
    k = next(i for i, b in enumerate(BLOCKS) if re.match(b[1], name)); mem = master.startswith("aurora7")
    a = area.setdefault(k, [0, 0, 0]); a[mem] += w * h; a[2] += 1
    box = [x * s, H - (y + h) * s, max(x * s, (x + w) * s - 0.7), max(H - (y + h) * s, H - y * s - 0.7)]
    if mem: d.rectangle(box, fill=mix(BLOCKS[k][2], 0.45), outline="#15171c", width=max(1, W // 700))
    else: d.rectangle(box, fill=BLOCKS[k][2])
font = ImageFont.load_default(size=W // 50); small = ImageFont.load_default(size=W // 66); y = W // 40
for k, b in enumerate(BLOCKS):
    if k not in area: continue
    cells, mem, n = area[k]; print(f"{b[0]:20} {n:8,} cells {cells:9,.0f} um2 cells {mem:9,.0f} um2 memories")
    d.rectangle([W + W // 50, y, W + W // 20, y + W // 33], fill=b[2])
    d.text((W + W // 15, y - W // 200), b[0], font=font, fill="white")
    d.text((W + W // 15, y + W // 50), f"{(cells + mem) / 1e6:.3f} mm2", font=small, fill="#b8bcc6"); y += W // 20
d.text((W + W // 50, y + W // 50), "Lighter: memories\n" + f"Square: {dw / 1000:.2f} x {dh / 1000:.2f} mm", font=small, fill="#b8bcc6", spacing=W // 120)
im.save(sys.argv[2])
