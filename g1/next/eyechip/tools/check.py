"""check.py --photos DIR: the eye chip, driven through its pins only, in all situations at once (four at a time).
The reference is a plain Python model: what the camera's colour filter gives, what the detector should see of it,
TensorFlow Lite's answer, which cells are then grey, and SHA-256. Every byte on the pins is compared."""
import argparse, concurrent.futures, pathlib, re, struct, subprocess, sys, hashlib
import numpy as np
from PIL import Image, ImageOps
HERE = pathlib.Path(__file__).resolve().parents[1]; B = HERE / "build"; sys.path.insert(0, str(HERE.parents[1] / "rev1" / "tools"))
from eye_image import build, RED, BLUE, CAMERA
from person_net import scores
p = argparse.ArgumentParser(); p.add_argument("--photos", required=True); p.add_argument("--only", help="part of a test's name"); a = p.parse_args()

def sensor(path, at=0):
    """640 x 480 bytes as a colour sensor gives them: linear light, weak red and blue, red upper left, or lower right with at=3"""
    x = np.asarray(ImageOps.fit(ImageOps.exif_transpose(Image.open(path)).convert("RGB"), (640, 480), Image.BILINEAR)) / 255.
    x = np.round(255 * x ** 2.2 * (.55, 1, .65)).astype(np.uint8); r = x[..., 1].copy(); s, t = (1, 0) if at else (0, 1); r[s::2, s::2] = x[s::2, s::2, 0]; r[t::2, t::2] = x[t::2, t::2, 2]; return r
AT, TO = [0, 4, 8, 16, 32, 64, 128, 256], [0, 38, 53, 73, 99, 136, 186, 256]
def bend(v): i = np.searchsorted(AT, v, "right") - 1; x, y = np.array(AT), np.array(TO); return y[i] + (v - x[i]) * (y[i + 1] - y[i]) // (x[i + 1] - x[i])
def detector_sees(m, at=0):
    s, t = (1, 0) if at else (0, 1)
    m = m.astype(int); gain = lambda v, g: np.minimum(255, v * round(64 * g) >> 6)
    r, g, b = bend(gain(m[s::2, s::2], RED)) >> 3, bend((m[0::2, 1::2] + m[1::2, 0::2] + 1) >> 1) >> 2, bend(gain(m[t::2, t::2], BLUE)) >> 3
    return np.stack([r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2], -1).astype(np.uint8)

files = sorted(pathlib.Path(a.photos).glob("*.jpg")); mosaics = [sensor(f) for f in files] + [sensor(f, 3) for f in files[4:6]]
# name: (pictures, options of the test bench, options of build, what must happen)
T = {f"detector, photos {i + 1} and {i + 2}": ([i, i + 1], {"n": 2, "photo": 1}, {}, "sees") for i in range(0, len(files) - 1, 2)}
T["detector, a map that gets old, red lower right"] = ([6, 7], {"n": 2, "photo": 1}, {"every": 4, "after": 3, "age": 4, "red_at": 3}, "sees")
quick = lambda **k: {"n": 2, **k}; tiny = {"tiny": True, "every": 1, "after": 1}
T |= {"people uncovered by software alone": ([3], quick(photo=2), tiny, "covered"), "people uncovered by the wearer": ([3], quick(photo=3), tiny, "open"),
      "lamp dead": ([3], quick(photo=3, lamp="dead"), tiny, "grey"), "lamp's check tied high": ([3], quick(photo=3, lamp="tied"), tiny, "none"), "lamp dies during the photo": ([3], quick(photo=3, lamp="dies"), tiny, "partly"),
      "another detector": ([3], quick(photo=3), {**tiny, "swap": True}, "refused"), "another threshold": ([3], quick(photo=3), {**tiny, "relock": True}, "refused"), "empty fuses": ([3], quick(photo=3), {**tiny, "empty": True}, "refused"),
      "camera does not answer": ([3], quick(photo=3, deaf=1), tiny, "refused"), "a line is too short": ([3], quick(photo=3, short=1), tiny, "partly"), "the picture ends early": ([3], quick(photo=3, cut=1), tiny, "cut")}

def test(name):
    which, opt, how, must = T[name]; how = dict(how); swap, relock, empty = (how.pop(k, False) for k in ("swap", "relock", "empty")); tag = B / re.sub(r"\W+", "-", name)
    image, lock, mark = build(**how); every, after, age = lock >> 48 & 15, lock >> 52 & 15, lock >> 56 & 31; err = []
    fused = bytes(32) if empty else mark; pathlib.Path(f"{tag}.fuses").write_text("\n".join(f"{x:08x}" for x in struct.unpack(">8I", fused)) + "\n")
    if swap: image = bytes([image[0] ^ 1]) + image[1:]
    if relock: lock ^= 1 << 30
    pathlib.Path(f"{tag}.net").write_bytes(image); pathlib.Path(f"{tag}.raw").write_bytes(b"".join(mosaics[i].tobytes() for i in which))
    r = subprocess.run([str(B / "chipsim"), f"{tag}.net", f"{lock:x}", f"{tag}.raw", str(tag), f"+fuses={tag}.fuses", *(f"{k}={v}" for k, v in opt.items())], capture_output=True, text=True)
    if r.returncode: return name, ["simulator: " + r.stderr[-300:]], ""
    log = pathlib.Path(f"{tag}.log").read_text().splitlines(); get = lambda w: [[int(x, 16) for x in l.split()[1:]] for l in log if l.startswith(w + " ")]
    ok = lambda c, what: None if c else err.append(what)
    ok(get("id") == [[0x45594532]], "ID"); status = get("status")[0][0]
    ok("without lamp 0" in log[-1] and log[-1].endswith("rest 0"), log[-1])
    maps = np.unpackbits(np.frombuffer(pathlib.Path(f"{tag}.maps").read_bytes(), np.uint8).reshape(-1, 40), axis=1, bitorder="little")[:, :300].reshape(-1, 15, 20).astype(bool)
    raw = pathlib.Path(f"{tag}.pics").read_bytes(); pics = []
    while raw: n = struct.unpack_from("<I", raw)[0]; pics.append(raw[4:4 + n]); raw = raw[4 + n:]
    shots = [int(l.split("status ")[1].split()[0], 16) for l in log if l.startswith("photo ")]; note = f"{len(maps)} maps, {len(pics)} photos"
    if must == "refused":
        ok(status & 0x10 == 0 and status & (0x40 if "deaf" in opt else 0x20), f"status {status:x}"); ok(not pics and not any(s & 6 for s in shots) and maps.all(), "it did something"); 
        if "deaf" not in opt: ok(not any(l.startswith("i2c") for l in log), "camera was set up")
        return name, err, "nothing comes out"
    ok(status & 0x70 == 0x10, f"status {status:x}"); i2c = get("i2c"); ok(i2c == [[e[0] << 1, e[1] >> 8, e[1] & 255, e[2]] for e in CAMERA if e[0] != "wait"], f"i2c {i2c}")
    if must == "none": ok(not pics and not any(s & 6 for s in shots), "a photo came"); return name, err, "no photo"
    see = [detector_sees(mosaics[i], how.get("red_at", 0)) for i in which]; want = scores(see) >= np.int8(lock >> 24 & 255) if must == "sees" else np.ones((len(maps), 15, 20), bool)
    ok(len(maps) == opt["n"] and (maps == want[:len(maps)]).all(), f"maps: {maps.sum((1, 2))} cells, {want.sum((1, 2))} expected")
    first = int([l for l in log if l.startswith("first")][0].split()[1]); base = get("count")[0][0]; ok(len(pics) >= opt["n"] and len(shots) >= len(pics) - 1, "photos missing"); good = 0
    for k, pic, s, h, st in zip([int(l.split()[2][:-1]) for l in log if l.startswith("photo ")], pics, shots, get("hash"), get("statement")):       # k: camera pictures since the first
        src = mosaics[which[min(k // every, len(which) - 1)]]; m = (k - after) // every; mk = want[m] if k >= after and must == "sees" and after + (k - after) % every <= age else np.ones((15, 20), bool); cover = np.zeros((15, 20), bool)
        for y, x in zip(*np.nonzero(mk)): cover[max(y - 1, 0):y + 2, max(x - 1, 0):x + 2] = True
        if must in ("open", "partly"): cover[:] = False
        exp = np.where(np.kron(cover, np.ones((32, 32), bool)), 0x80, src).astype(np.uint8)
        if must == "cut": ok(s & 2 == 0 and len(pic) == 640 * 300, f"cut: {s:x} {len(pic)}"); continue
        if must == "grey": ok(s & 6 == 4 and set(pic) == {0x80}, f"lamp dead: {s:x}"); continue
        if must == "partly":
            g = np.frombuffer(pic, np.uint8); e = np.delete(exp.ravel(), 100 * 640 + 639) if "short" in opt else exp.ravel(); 
            if len(g) != len(e): err.append(f"{len(g)} bytes, {len(e)} expected"); continue
            n = int((g != e).argmax()); ok(s & 6 == 4 and len(g) == len(e) and (n or k and "lamp" in opt) and (g[:n] == e[:n]).all() and (g[n + 1:] == 0x80).all(), f"from pixel {n}: {s:x} {len(g)}")
            if "short" in opt: ok(n <= 101 * 640, "grey too late")
            continue
        body = struct.pack("<32I", *st); info = int.from_bytes(body[24:64], "little")
        right = pic == exp.tobytes() and s & 6 == 2 and list(struct.unpack(">8I", hashlib.sha256(body + pic).digest())) == h and body[:16] == b"AURORAEYE2 photo" and body[96] == (must == "open") == s >> 10 & 1
        right &= st[4] == base + 1 + k and info == sum(1 << int(i) for i in np.flatnonzero(mk.ravel())) and list(st[16:24]) == list(struct.unpack(">8I", mark)); good += right
        if not right: err.append(f"photo {k}: pixels {pic == exp.tobytes()} ({len(pic)}), status {s:x}, count {st[4]}")
    if must in ("sees", "open", "covered"): note += f", {good} photos right in every byte"
    if must == "sees": note += f"; people in {maps.sum((1, 2)).tolist()} cells like TensorFlow Lite; {[l for l in log if l.startswith('loaded')][0]}"
    return name, err, note

bad = 0
with concurrent.futures.ThreadPoolExecutor(4) as e:
    for name, err, note in e.map(test, [n for n in T if not a.only or a.only in n]):
        bad += bool(err); print(f"{'FAIL' if err else 'ok  '} {name}: {'; '.join(err[:4]) if err else note}", flush=True)
sys.exit("FAIL" if bad else print("PASS"))
