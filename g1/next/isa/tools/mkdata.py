#!/usr/bin/env python3
"""mkdata.py OUT: pictures and text for sw/bench.c, loaded at 0x82000000.
  0       photo, 320 x 240 RGB565 (rev 1's test photo)      0x26000  the next frame: noise, and a piece has moved
  0x4C000 how much text covers each pixel, 320 x 240 bytes  0x60000  the same: text on a see-through panel
  0x74000 both frames shrunk to 80 x 60 (as rev 1's image block can), 9600 bytes each"""
import pathlib, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
R = pathlib.Path(__file__).resolve().parents[3]; rng = np.random.default_rng(1)
im = np.asarray(Image.open(R / "rev1/docs/img/photo-received.jpg").convert("RGB").resize((320, 240))).astype(int)
def to565(a): a = np.clip(a, 0, 255).astype(np.uint16); return (a[..., 0] >> 3 << 11 | a[..., 1] >> 2 << 5 | a[..., 2] >> 3).astype("<u2")
noisy = lambda a: a + rng.normal(0, 3, a.shape).round().astype(int)
nxt = im.copy(); nxt[100:150, 180:230] = im[100:150, 168:218]
f1, f2 = noisy(im), noisy(nxt); small = lambda a: a.reshape(60, 4, 80, 4, 3).mean((1, 3)).round().astype(int)
font = lambda b, s: ImageFont.truetype(f"/usr/share/fonts/truetype/dejavu/DejaVuSans{b}.ttf", s)
def words(bg):
    t = Image.new("L", (320, 240), 0); d = ImageDraw.Draw(t)
    if bg: d.rectangle((0, 150, 319, 239), fill=bg)
    d.text((8, 4), "Unit 2", 255, font("-Bold", 22)); d.text((220, 8), "12:41  78 %", 255, font("", 15))
    for i, l in enumerate(("Person at the north gate", "Two people went inside", "Say \"photo\" to send a picture")): d.text((8, 160 + 24 * i), l, 255, font("", 15))
    return np.asarray(t)
blob = bytearray(0x80000)
for at, a in ((0, to565(f1)), (0x26000, to565(f2)), (0x4C000, words(0)), (0x60000, words(110)), (0x74000, to565(small(f1))), (0x74000 + 9600, to565(small(f2)))):
    b = a.tobytes(); blob[at:at + len(b)] = b
open(sys.argv[1], "wb").write(blob)
c = words(0).reshape(-1, 4); print(f"text touches {(c.max(1) > 0).mean():.1%} of the groups of four pixels, panel {(words(110).reshape(-1, 4).max(1) > 0).mean():.1%}")
