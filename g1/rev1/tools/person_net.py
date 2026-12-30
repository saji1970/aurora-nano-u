"""Files for the full-chip test:
  person_net.py OUT_DIR                   person.net: the person detector for the NPU2
  person_net.py OUT_DIR --photos DIR N    also N photos from DIR (half with people, by DIR/labels.json)
     camera.bin   the photos as 320 x 240 RGB565, for the simulated camera
     expect.txt   per photo, from TensorFlow Lite: best score, number of places; label, name
     test.bin     network, photos and all scores together, for sw/baremetal/npu2_test.c
"""
import argparse, json, pathlib, struct, sys
import numpy as np
from PIL import Image, ImageOps
ROOT = pathlib.Path(__file__).resolve().parents[2] / "npu2"; sys.path.insert(0, str(ROOT / "tools"))
from compile import compile_net
NET = ROOT / "nets" / "person_320x240.tflite"

def camera(path):
    """a photo as the camera would see it: middle part in 4:3, 320 x 240, RGB565; and the 8-bit values the NPU2 makes of it"""
    from check import to565
    im = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
    return to565(np.asarray(ImageOps.fit(im, (320, 240), Image.BILINEAR)))

def scores(pictures):
    """INT8 scores of all cells, from TensorFlow Lite's reference kernels"""
    from ai_edge_litert.interpreter import Interpreter, OpResolverType
    i = Interpreter(str(NET), experimental_op_resolver_type=OpResolverType.BUILTIN_REF); i.allocate_tensors(); out = []
    for p in pictures:
        i.set_tensor(i.get_input_details()[0]["index"], (p.astype(np.int16) - 128).astype(np.int8)[None]); i.invoke()
        out.append(i.get_tensor(i.get_output_details()[0]["index"])[0, ..., 0].copy())
    return np.array(out)

def places(mark):
    """groups of marked cells that touch, corners included"""
    left = set(zip(*np.nonzero(mark))); n = 0
    while left:
        todo = [left.pop()]; n += 1
        while todo:
            y, x = todo.pop(); near = {(y + a, x + b) for a in (-1, 0, 1) for b in (-1, 0, 1)} & left; left -= near; todo += near
    return n

def main():
    a = argparse.ArgumentParser(); a.add_argument("out"); a.add_argument("--photos", nargs=2); a = a.parse_args()
    out = pathlib.Path(a.out); out.mkdir(parents=True, exist_ok=True)
    net = compile_net(str(NET)); threshold = json.loads(NET.with_suffix(".json").read_text())["threshold"]
    gh, gw, _ = net.stages[-1].shape; end = net.out_addr + net.out_bytes
    blob = struct.pack("<4s9Ii20x", b"ANET", 2, len(net.image), net.in_addr, net.in_bytes, net.out_addr, net.out_bytes, net.end - end, gw, gh, threshold) + net.image
    (out / "person.net").write_bytes(blob)
    print(f"person.net: {len(blob)} bytes")
    if not a.photos: return
    d, n = pathlib.Path(a.photos[0]), int(a.photos[1]); labels = json.loads((d / "labels.json").read_text())
    names = sorted(labels); people = [x for x in names if labels[x]]; none = [x for x in names if not labels[x]]
    names = [x for p in zip(people, none) for x in p][:n]
    cam, seen = zip(*(camera(d / x) for x in names)); cam = np.stack(cam).astype("<u2").tobytes(); ref = scores(seen)
    (out / "camera.bin").write_bytes(cam)
    (out / "expect.txt").write_text("".join(f"{r.max()} {places(r >= threshold)} {int(labels[x])} {x}\n" for r, x in zip(ref, names)))
    # test.bin: count, offset of the photos, offset of the scores; network at 4096
    at = (4096 + len(blob) + 4095) & ~4095
    (out / "test.bin").write_bytes(struct.pack("<3I", len(names), at, at + len(cam)).ljust(4096, b"\0") + blob.ljust(at - 4096, b"\0") + cam + ref.tobytes())
    right = sum((r.max() >= threshold) == bool(labels[x]) for r, x in zip(ref, names))
    print(f"{len(names)} photos, TensorFlow Lite is right on {right}")

if __name__ == "__main__": main()
