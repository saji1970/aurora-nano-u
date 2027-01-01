"""check.py --photos DIR: photos through the simulated eye. The maps must equal TensorFlow Lite's scores
against the threshold; the photos in RAM must be the camera's pixels with grey over the people, and the
hashes must be those Python computes."""
import argparse, hashlib, pathlib, struct, subprocess, sys
import numpy as np
from eye_net import place, NET, NPU2
sys.path.insert(0, str(NPU2.parent / "rev1" / "tools"))
from person_net import camera, scores
HERE = pathlib.Path(__file__).resolve().parents[1]; B = HERE / "build"
a = argparse.ArgumentParser(); a.add_argument("--photos", required=True); a.add_argument("--n", type=int, default=99); a.add_argument("--skip", type=int, default=0); a.add_argument("--cpp", type=int, default=24)
a.add_argument("--blank", type=int, default=4800000); a.add_argument("--every", type=int, default=1); a.add_argument("--after", type=int, default=1)
a.add_argument("--stall", type=int, default=0); a.add_argument("--uncovered", choices=("software", "wearer")); a.add_argument("--no-photo", action="store_true"); a.add_argument("--late", action="store_true", help="the detector gets too little time: every map must be full"); a = a.parse_args()
image, cfg, out, words, net = place(); names = sorted(pathlib.Path(a.photos).glob("*.jpg"))[a.skip:][:a.n]
cam, seen = zip(*(camera(p) for p in names)); cam = np.stack(cam).astype("<u2"); thr = np.int8(cfg >> 24)
want = scores(seen) >= thr
if a.late: want[:] = True
tag = B / f"run{a.cpp}-{a.blank}-{a.every}-{a.late}-{a.skip}-{a.no_photo}-{a.uncovered}"; pathlib.Path(f"{tag}.bin").write_bytes(image); pathlib.Path(f"{tag}.in").write_bytes(cam.tobytes())
print(f"eye memory: {words} words = {words * 8 / 1024:.0f} KB, of it commands and weights {len(image) / 1024:.0f} KB; the detector alone 64 KB more")
r = subprocess.run([str(B / "eyesim"), f"{tag}.bin", hex(cfg), f"{tag}.in", str(tag), *map(str, (a.cpp, a.blank, a.every, a.after, {"software": 2, "wearer": 3}.get(a.uncovered, int(not a.no_photo)), a.stall))], capture_output=True, text=True)
print(r.stdout, r.stderr); bad = r.returncode != 0
h = lambda b: list(struct.unpack(">8I", hashlib.sha256(b).digest()))
got_net = [int(x, 16) for x in [l for l in r.stdout.splitlines() if l.startswith("net")][0].split()[1:]]
if got_net != h(image + struct.pack("<Q", cfg)): bad = True; print("hash of the network: WRONG")
m = np.frombuffer(pathlib.Path(f"{tag}.map").read_bytes(), np.uint8).reshape(len(names), 40); maps = np.unpackbits(m, axis=1, bitorder="little")[:, :300].reshape(-1, 15, 20).astype(bool)
for n, g, w in zip(names, maps, want):
    if (g != w).any(): bad = True
    print(f"{n.name}: {g.sum()} cells with a person, " + ("same as TensorFlow Lite" if (g == w).all() else f"WRONG, {w.sum()} expected"))
raw = pathlib.Path(f"{tag}.photo").read_bytes(); step = 128 + 153600 + 32; count = 0
for k in range(len(raw) // step):
    p = raw[k * step:(k + 1) * step]; body, hw = p[:-32], list(struct.unpack("<8I", p[-32:])); src = cam[min(k, len(names) - 1)]
    mk = np.ones((15, 20), bool) if k == 0 else want[k - 1]               # before the first map everything is covered
    cover = np.zeros((15, 20), bool)
    for y, x in zip(*np.nonzero(mk)): cover[max(y - 1, 0):y + 2, max(x - 1, 0):x + 2] = True
    if a.uncovered == "wearer": cover[:] = False
    exp = np.where(np.kron(cover, np.ones((16, 16), bool)), 0x8410, src).astype("<u2")
    ok = (np.frombuffer(body[128:], "<u2").reshape(240, 320) == exp).all() and hw == h(body) and body[:16] == b"AURORAEYE1 photo"
    ok &= (np.unpackbits(np.frombuffer(body[24:64], np.uint8), bitorder="little")[:300].reshape(15, 20).astype(bool) == mk).all() and list(struct.unpack("<8I", body[64:96])) == got_net and body[96] == (a.uncovered == "wearer")
    count += ok; bad |= not ok
if not a.no_photo: print(f"{count} of {len(raw) // step} photos in RAM: right pixels, {'people shown as the wearer allowed' if a.uncovered == 'wearer' else 'people covered'}, hash and statement right")
sys.exit("FAIL" if bad else print("PASS"))
