"""camera_kind.py WORK [N]: which camera does the person detector need? Fetches the 5,000 photos of COCO val2017 into WORK
(4.6 GB as plain pixels), and shows them to TensorFlow Lite the way different sensors and the chip would.
Results: ../results/camera.txt. Needs pip: ai-edge-litert pillow numpy"""
import io, json, os, pathlib, sys, urllib.request, zipfile
from concurrent.futures import ProcessPoolExecutor
from multiprocessing.pool import ThreadPool
import numpy as np
from PIL import Image
S = "https://s3.amazonaws.com/images.cocodataset.org/"; W = sys.argv[1] + "/"; NET = str(pathlib.Path(__file__).resolve().parents[3] / "npu2/nets/person_320x240.tflite")
def one(a):
    for _ in range(4):
        try:
            im = Image.open(io.BytesIO(urllib.request.urlopen(S + "val2017/" + a[1], timeout=30).read())).convert("RGB"); w0, h0 = im.size; w = min(w0, h0 * 4 / 3); h = w * .75; x, y = (w0 - w) / 2, (h0 - h) / 2
            return a[0], np.asarray(im.resize((640, 480), Image.BILINEAR, box=(x, y, x + w, y + h)))
        except Exception as e: err = e
    sys.exit(f"{a[1]}: {err}")
def chunk(c):
    X = np.lib.format.open_memmap(W + "vga.npy", "r+")
    with ThreadPool(12) as t:
        for k, v in t.imap_unordered(one, c): X[k] = v
def fetch():
    if not os.path.exists(W + "ann.zip"): urllib.request.urlretrieve(S + "annotations/annotations_trainval2017.zip", W + "ann.zip")
    a = json.loads(zipfile.ZipFile(W + "ann.zip").read("annotations/instances_val2017.json")); P, lab = {}, []
    for x in a["annotations"]:
        if x["category_id"] == 1: P.setdefault(x["image_id"], []).append(x["bbox"] + [x["iscrowd"]])
    I = sorted(a["images"], key=lambda i: i["id"])
    for i in I:                                            # 1 a person fills half a percent of the picture, 0 nobody, -1 unclear; as in npu2/train/data.py
        w0, h0 = i["width"], i["height"]; w = min(w0, h0 * 4 / 3); h = w * .75; X, Y = (w0 - w) / 2, (h0 - h) / 2; sure = there = False
        for bx, by, bw, bh, c in P.get(i["id"], []):
            q = np.array([(bx - X) / w, (by - Y) / h, (bx + bw - X) / w, (by + bh - Y) / h]); full = (q[2] - q[0]) * (q[3] - q[1]); q = q.clip(0, 1); v = (q[2] - q[0]) * (q[3] - q[1])
            there |= v > 0; sure |= bool(v > 0 and ((not c and v >= .005 and v >= .3 * full) or (c and v >= .02)))
        lab.append(1 if sure else -1 if there else 0)
    np.lib.format.open_memmap(W + "vga.npy", "w+", np.uint8, (len(I), 480, 640, 3)).flush(); L = [(k, i["file_name"]) for k, i in enumerate(I)]
    with ProcessPoolExecutor(4) as e: list(e.map(chunk, [L[i:i + 250] for i in range(0, len(L), 250)]))
    np.save(W + "lab.npy", np.array(lab))
KX, KY = np.array([0, 4, 8, 16, 32, 64, 128, 256]), np.array([0, 38, 53, 73, 99, 136, 186, 256])
i_ = np.searchsorted(KX, np.arange(256), "right") - 1; CURVE = KY[i_] + (np.arange(256) - KX[i_]) * (KY[i_ + 1] - KY[i_]) // (KX[i_ + 1] - KX[i_])
NAMES = ["full colour, 320 x 240", "black and white sensor", "colour sensor, already corrected", "colour sensor, linear, nothing corrected", "  gains only", "  gains and curve (the chip)", "  the same, red 25 % too strong, blue 20 % too weak", "  the same, half the light"]
def views(x):
    quad = lambda v: (v[0::2, 0::2] + v[0::2, 1::2] + v[1::2, 0::2] + v[1::2, 1::2] + 2) >> 2
    bay = lambda x: [x[0::2, 0::2, 0].astype(int), (x[0::2, 1::2, 1].astype(int) + x[1::2, 0::2, 1] + 1) >> 1, x[1::2, 1::2, 2].astype(int)]
    raw = lambda e: bay(np.round(255 * (x / 255.) ** 2.2 * np.array([.55, 1, .65]) * e).astype(int)); g = lambda v, f: np.minimum(255, v * round(64 * f) >> 6)
    fix = lambda A, a=1., b=1.: [g(A[0], a / .55), A[1], g(A[2], b / .65)]; A = raw(1); v = x.astype(int); m = quad((77 * v[..., 0] + 150 * v[..., 1] + 29 * v[..., 2] + 128) >> 8)
    return [[quad(v[..., c]) for c in range(3)], [m] * 3, bay(x), A, fix(A)] + [[CURVE[c] for c in y] for y in (fix(A), fix(A, 1.25, .8), fix(raw(.5)))]
def see(a):
    from ai_edge_litert.interpreter import Interpreter
    X = np.load(W + "vga.npy", mmap_mode="r"); i = Interpreter(NET, num_threads=1); i.allocate_tensors(); p, q = i.get_input_details()[0]["index"], i.get_output_details()[0]["index"]; o = np.zeros((len(NAMES), a[1] - a[0]), int)
    for k in range(*a):
        for j, v in enumerate(views(X[k])):
            r, g, b = v[0] >> 3, v[1] >> 2, v[2] >> 3; i.set_tensor(p, (np.stack([r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2], -1) - 128).astype(np.int8)[None]); i.invoke(); o[j, k - a[0]] = i.get_tensor(q)[0, ..., 0].max()
    return o
if __name__ == "__main__":
    if not os.path.exists(W + "lab.npy"): fetch()
    lab = np.load(W + "lab.npy"); n = min(len(lab), int(sys.argv[2]) if len(sys.argv) > 2 else 5000); lab = lab[:n]
    with ProcessPoolExecutor(4) as e: R = np.concatenate(list(e.map(see, [(a, min(a + 125, n)) for a in range(0, n, 125)])), 1)
    for name, s in zip(NAMES, R):
        p, q = s[lab == 1], s[lab == 0]; t = next(t for t in range(-128, 129) if (q >= t).mean() <= .0425)
        print(f"{name:55s} found {(p >= 52).mean():.1%}, false alarms {(q >= 52).mean():.1%} | at 4.2 % false alarms: {(p >= t).mean():.1%} (threshold {t})")
