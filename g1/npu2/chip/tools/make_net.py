"""Files for the full-chip test:
  make_net.py OUT_DIR                   person.net: the person detector for the NPU2
  make_net.py OUT_DIR --photos DIR N    also N photos from DIR (half with people, by DIR/labels.json)
     camera.bin   the photos as 320 x 240 RGB565, for the simulated camera
     expect.txt   per photo: scores of TensorFlow Lite, label, name
     test.bin     network, photos and scores together, for sw/baremetal/npu2_test.c
"""
import argparse, json, pathlib, struct, sys
import numpy as np
from PIL import Image, ImageOps
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "tools"))
from check import model, reference, to565
from compile import compile_net

def camera(path):
    """a photo as the camera would see it: middle part in 4:3, 320 x 240"""
    im = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
    return to565(np.asarray(ImageOps.fit(im, (320, 240), Image.BILINEAR)))[0]

def shrink(px):
    """sw/shrink.h: exact average of 10/3 x 5/2 pixels, integers only"""
    def weights(n, num, den):          # n outputs, each num/den inputs wide
        w = np.zeros((n, n * num // den), np.int64)
        for o in range(n):
            for i in range(w.shape[1]): w[o, i] = max(0, min(den * i + den, num * (o + 1)) - max(den * i, num * o))
        return w
    wy, wx = weights(96, 5, 2), weights(96, 10, 3)
    ch = [(wy @ c.astype(np.int64) @ wx.T + 25) // 50 for c in (px >> 11, px >> 5 & 63, px & 31)]
    return (ch[0] << 11 | ch[1] << 5 | ch[2]).astype(np.uint16)

def values(px565):
    """RGB565 to the INT8 input that the NPU2 makes of it"""
    r, g, b = (px565 >> 11).astype(int), (px565 >> 5 & 63).astype(int), (px565 & 31).astype(int)
    return (np.stack([r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2], -1) - 128).astype(np.int8)

def main():
    a = argparse.ArgumentParser(); a.add_argument("out"); a.add_argument("--photos", nargs=2); a = a.parse_args()
    out = pathlib.Path(a.out); out.mkdir(parents=True, exist_ok=True)
    net = compile_net(model())
    blob = struct.pack("<4s6I36x", b"ANET", 1, len(net.image), net.in_addr, net.in_bytes, net.out_addr, net.out_bytes) + net.image
    (out / "person.net").write_bytes(blob)
    print(f"person.net: {len(blob)} bytes")
    if not a.photos: return
    d, n = pathlib.Path(a.photos[0]), int(a.photos[1]); labels = json.loads((d / "labels.json").read_text())
    names = sorted(labels); people = [x for x in names if labels[x]]; none = [x for x in names if not labels[x]]
    names = [x for p in zip(people, none) for x in p][:n]
    cam = np.stack([camera(d / x) for x in names]); small = np.stack([shrink(c) for c in cam])
    ref, _ = reference(model(), values(small))
    (out / "camera.bin").write_bytes(cam.astype("<u2").tobytes())
    (out / "expect.txt").write_text("".join(f"{r[0]} {r[1]} {int(labels[x])} {x}\n" for r, x in zip(ref, names)))
    # test.bin: count, offset of the photos, then per photo two scores; network at 4096
    at = (4096 + len(blob) + 4095) & ~4095
    head = struct.pack("<2I", len(names), at) + b"".join(struct.pack("<2i", *map(int, r)) for r in ref)
    (out / "test.bin").write_bytes(head.ljust(4096, b"\0") + blob.ljust(at - 4096, b"\0") + cam.astype("<u2").tobytes())
    right = sum((r[1] > r[0]) == bool(labels[x]) for r, x in zip(ref, names))
    print(f"{len(names)} photos, TensorFlow Lite is right on {right}")

if __name__ == "__main__": main()
