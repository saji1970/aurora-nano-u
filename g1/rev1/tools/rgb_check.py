#!/usr/bin/env python3
"""The picture of the parallel display test, as it arrived at the pins: rgb_check.py picture.ppm"""
import sys
d = open(sys.argv[1], "rb").read().split(b"\n", 3)
w, h = map(int, d[1].split()); px, bad = d[3], 0
for y in range(h):
    for x in range(w):
        v = (x * 73 + y * 1579) & 0xFFFF; o = 3 * (y * w + x)
        bad += (px[o] >> 3 << 11 | px[o + 1] >> 2 << 5 | px[o + 2] >> 3) != v
ok = (w, h) == (640, 400) and not bad
print(f"parallel display: {w} x {h}, {bad} of {w * h} pixels wrong: {'PASS' if ok else 'FAIL'}")
sys.exit(not ok)
