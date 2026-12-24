#!/usr/bin/env python3
"""Start-up picture for the boot ROM: 640 x 480 RGB565. Usage: mksplash.py OUT [PNG]"""
import sys
from PIL import Image, ImageDraw, ImageFont
F = "/usr/share/fonts/truetype/dejavu/DejaVuSans"
img = Image.new("RGB", (640, 480))                     # black is transparent on the glasses
d = ImageDraw.Draw(img)
big, small = ImageFont.truetype(F + "-Bold.ttf", 56), ImageFont.truetype(F + ".ttf", 16)
word, gap = "AURORA", 14
x = (640 - sum(d.textlength(c, big) for c in word) - gap * (len(word) - 1)) / 2
for i, c in enumerate(word):
    t = i / (len(word) - 1)
    d.text((x, 190), c, font=big, fill=tuple(int(a + (b - a) * t) for a, b in zip((90, 230, 240), (120, 160, 255))))
    x += d.textlength(c, big) + gap
d.text((320, 290), "starting", font=small, fill=(150, 160, 175), anchor="mm")
out = bytearray()
px = img.tobytes()
for r, g, b in zip(px[0::3], px[1::3], px[2::3]):
    out += ((r >> 3) << 11 | (g >> 2) << 5 | b >> 3).to_bytes(2, "little")
open(sys.argv[1], "wb").write(out)
if len(sys.argv) > 2:
    img.save(sys.argv[2])
