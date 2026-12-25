#!/usr/bin/env python3
"""Check the image block (build/image_tb) against Pillow and plain arithmetic.

JPEG files must open in Pillow and come within 0.6 dB of a file Pillow itself makes
from the same picture with the same tables; shrunk pictures must match exactly."""
import io, os, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

B = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../build"); D = os.path.join(B, "image-test"); os.makedirs(D, exist_ok=True)
rng = np.random.default_rng(5)

def scene(w, h):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    a = np.stack([90 + 120 * y / h, 150 + 60 * np.sin(x / w * 6), 220 - 160 * y / h], -1)
    im = Image.fromarray(a.clip(0, 255).astype(np.uint8)); d = ImageDraw.Draw(im)
    for i in range(60):
        p, q = rng.integers(0, w), rng.integers(0, h); s = int(rng.integers(6, max(8, w // 6))); c = tuple(int(v) for v in rng.integers(0, 256, 3))
        (d.ellipse if i & 1 else d.rectangle)((p, q, p + s, q + s * 2 // 3), fill=c)
        d.text((int(rng.integers(0, w)), int(rng.integers(0, h))), "UNIT 2 GATE", fill=c[::-1])
    a = np.asarray(im.filter(ImageFilter.GaussianBlur(0.7))).astype(np.int16) + rng.integers(-3, 4, (h, w, 3))
    return a.clip(0, 255).astype(np.uint8)
def to565(a): a = a.astype(np.uint16); return (a[..., 0] >> 3 << 11 | a[..., 1] >> 2 << 5 | a[..., 2] >> 3).astype("<u2")
def from565(p):
    r, g, b = p >> 11, p >> 5 & 63, p & 31
    return np.stack([r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2], -1).astype(np.int64)
def shrink(a, s):
    h, w, _ = a.shape; m = a.reshape(h // s, s, w // s, s, 3).sum((1, 3)); return (m + s * s // 2) // (s * s)
def psnr(a, b): e = np.mean((a.astype(float) - b.astype(float)) ** 2); return 99.0 if e == 0 else 10 * np.log10(255 ** 2 / e)

pics = {"scene": scene(320, 240), "hd": scene(1920, 1080), "noise": rng.integers(0, 256, (64, 64, 3), np.uint8), "flat": np.full((48, 32, 3), 200, np.uint8),
        "edges": (np.indices((64, 96)).sum(0)[..., None] // 5 % 2 * 255).repeat(3, 2).astype(np.uint8)}
jobs = [("scene", 1, 85, 0), ("scene", 1, 100, 0), ("scene", 1, 10, 30), ("scene", 2, 75, 0), ("scene", 1, 0, 30), ("scene", 4, 0, 0),
        ("noise", 1, 100, 50), ("noise", 1, 50, 0), ("noise", 4, 0, 60), ("flat", 1, 85, 0), ("edges", 1, 95, 0), ("edges", 2, 1, 10),
        ("hd", 1, 80, 0), ("hd", 2, 80, 0), ("hd", 4, 80, 0), ("hd", 8, 0, 0), ("hd", 8, 80, 20)]
for n, a in pics.items(): to565(a).tofile(f"{D}/{n}.565")

def run(j):
    n, s, q, stall = j; h, w, _ = pics[n].shape
    h -= h % s; out = f"{D}/{n}-{s}-{q}." + ("jpg" if q else "565")
    r = subprocess.run([f"{B}/image_tb", f"{D}/{n}.565", str(w), str(h), str(s), str(q), out, str(stall)], capture_output=True, text=True)
    if r.returncode: return j, False, f"test bench says {r.returncode} {r.stderr.strip()}"
    size, clocks, _ = map(int, r.stdout.split()); want = shrink(from565(to565(pics[n]))[:h], s)
    info = f"{size} bytes, {clocks} clocks, {clocks / (w * h):.2f} per input pixel"
    if not q:
        got = np.fromfile(out, "<u2").reshape(h // s, w // s)
        return j, bool((got == to565(want)).all()), info
    got = Image.open(out); got.load(); g = np.asarray(got.convert("RGB")); f = io.BytesIO()
    Image.fromarray(want.astype(np.uint8)).save(f, "JPEG", qtables=[got.quantization[0], got.quantization[1]], subsampling=2)
    p = np.asarray(Image.open(f).convert("RGB")); a, b = psnr(g, want), psnr(p, want)
    return j, g.shape == want.shape and a > b - 0.6, f"{a:.1f} dB, Pillow {b:.1f} dB and {len(f.getvalue())} bytes; {info}"

bad = 0
with ThreadPoolExecutor(max(1, (os.cpu_count() or 2) - 1)) as ex:
    for (n, s, q, st), ok, info in ex.map(run, jobs):
        bad += not ok; print("ok  " if ok else "FAIL", f"{n} 1/{s} " + (f"JPEG {q}" if q else "RGB565") + (f", busy RAM {st} %" if st else "") + ":", info)
print("FAIL" if bad else "PASS", f"{len(jobs) - bad} of {len(jobs)}"); sys.exit(bool(bad))
