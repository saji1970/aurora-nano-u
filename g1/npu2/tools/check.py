"""Runs the MLPerf Tiny person detector on the simulated NPU2 and compares it
with the TensorFlow Lite reference kernels, bit for bit.

  check.py                      random pictures: every layer, both memory models
  check.py --net FILE           another network, for example ../nets/person_320x240.tflite
  check.py --photos DIR --n N   N photos from DIR (DIR/labels.json: name -> 0/1, optional)
"""
import argparse, json, os, pathlib, re, subprocess, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
import numpy as np
from PIL import Image, ImageOps
from ai_edge_litert.interpreter import Interpreter, OpResolverType
sys.path.insert(0, str(pathlib.Path(__file__).parent))
from compile import compile_net

ROOT = pathlib.Path(__file__).resolve().parent.parent; B = ROOT / "build"
URL = "https://raw.githubusercontent.com/mlcommons/tiny/master/benchmark/training/visual_wake_words/trained_models/vww_96_int8.tflite"

def model():
    p = B / "vww_96_int8.tflite"
    if not p.exists(): B.mkdir(exist_ok=True); urllib.request.urlretrieve(URL, p)
    return str(p)

def to565(a):
    """uint8 RGB -> (RGB565 words, the 8-bit values the NPU makes of them)"""
    r, g, b = (a[..., 0] >> 3).astype(np.uint16), (a[..., 1] >> 2).astype(np.uint16), (a[..., 2] >> 3).astype(np.uint16)
    back = np.stack([r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2], -1).astype(np.uint8)
    return r << 11 | g << 5 | b, back

def reference(path, x, dumps=()):
    i = Interpreter(path, experimental_op_resolver_type=OpResolverType.BUILTIN_REF, experimental_preserve_all_tensors=bool(dumps))
    i.allocate_tensors(); inp = i.get_input_details()[0]["index"]; fc = [o for o in i._get_ops_details() if o["op_name"] == "FULLY_CONNECTED"][0]["outputs"][0]
    # the scores before softmax are only kept with preserve_all_tensors
    if not dumps:
        i = Interpreter(path, experimental_op_resolver_type=OpResolverType.BUILTIN_REF, experimental_preserve_all_tensors=True); i.allocate_tensors()
    out, layers = [], []
    for v in x:
        i.set_tensor(inp, v[None]); i.invoke(); out.append(i.get_tensor(fc)[0].copy()); layers.append({t: i.get_tensor(t).copy() for t in dumps})
    return np.array(out), layers

def simulate(net, words, exe="npu2sim-hyper", extra=(), tag="0", dump=False):
    d = B / f"run-{tag}"; d.mkdir(parents=True, exist_ok=True)
    (d / "net.bin").write_bytes(net.image); (d / "in.bin").write_bytes(words.astype("<u2").tobytes())
    n = net.dump_addr + sum(x[1] for x in net.dumps) - net.out_addr if dump else net.out_bytes
    r = subprocess.run([str(B / exe), d / "net.bin", hex(net.list), hex(net.in_addr), str(net.in_bytes), d / "in.bin", hex(net.out_addr), str(n), d / "out.bin", *map(str, extra)],
                       capture_output=True, text=True)
    if r.returncode: sys.exit(r.stdout + r.stderr)
    o = np.frombuffer((d / "out.bin").read_bytes(), np.int8).reshape(len(words), n)
    return o, [tuple(map(int, re.findall(r"\d+", l)[1:])) for l in r.stdout.splitlines() if l.startswith("run")]

def check_net(path, dump):
    """any network whose output is a picture of scores: test pictures, all layers if `dump`, else the end"""
    net = compile_net(path, dump=dump); _, h, w, _ = net.in_shape; rng = np.random.default_rng(1); yy, xx = np.mgrid[0:h, 0:w]
    pics = [rng.integers(0, 256, (h, w, 3), np.uint8), np.stack([xx * 255 // w, yy * 255 // h, (xx + yy) % 256], -1).astype(np.uint8)]
    ww, back = zip(*map(to565, pics)); x = (np.array(back).astype(np.int16) - 128).astype(np.int8)
    i = Interpreter(path, experimental_op_resolver_type=OpResolverType.BUILTIN_REF, experimental_preserve_all_tensors=dump); i.allocate_tensors(); bad = 0
    with ThreadPoolExecutor(2) as ex: res = list(ex.map(lambda p: simulate(net, ww[p][None], "npu2sim" if dump else "npu2sim-hyper", tag=f"net{p}{dump}", dump=dump), range(2)))
    for p in range(2):
        i.set_tensor(i.get_input_details()[0]["index"], x[p][None]); i.invoke(); o, runs = res[p]
        want = i.get_tensor(i.get_output_details()[0]["index"]).reshape(-1, net.out_channels); bad += (o[0, :net.out_bytes].reshape(-1, net.out_bytes // len(want))[:, :net.out_channels] != want).any()
        at = net.dump_addr - net.out_addr
        for q, (t, n, shape, c) in enumerate(net.dumps):
            got = o[0, at:at + n].reshape(shape)[..., :c]; at += n; d = (got != i.get_tensor(t).reshape(got.shape)).sum()
            if d: bad += 1; print(f"picture {p} layer {q} {net.stages[q].name} {net.stages[q].shape}: {d} of {got.size} values differ")
        print(f"picture {p}, {'every layer on its own' if dump else 'layers in bands'}: {'identical' if not bad else 'DIFFERENT'}, {runs[0][0]} clocks = {runs[0][0] / 50e3:.0f} ms, multipliers busy {runs[0][1] / runs[0][0]:.0%}, {runs[0][2] / 1024:.0f} KB of RAM traffic (planned {net.clocks:.0f} clocks)")
    return bad

def main():
    a = argparse.ArgumentParser(); a.add_argument("--photos"); a.add_argument("--n", type=int, default=200); a.add_argument("--jobs", type=int, default=os.cpu_count())
    a.add_argument("--net"); a = a.parse_args(); bad = 0
    if a.net: sys.exit("FAIL" if check_net(a.net, False) + check_net(a.net, True) else 0)
    path = model()
    if not a.photos:
        rng = np.random.default_rng(1); yy, xx = np.mgrid[0:96, 0:96]
        pics = [rng.integers(0, 256, (96, 96, 3), np.uint8), np.stack([xx * 2, yy * 2, (xx + yy)], -1).astype(np.uint8), np.zeros((96, 96, 3), np.uint8), np.full((96, 96, 3), 255, np.uint8)]
        w, back = zip(*map(to565, pics)); w = np.array(w); x = (np.array(back).astype(np.int16) - 128).astype(np.int8)
        net = compile_net(path, dump=True); ref, layers = reference(path, x, [d[0] for d in net.dumps])
        for exe in ("npu2sim", "npu2sim-hyper"):
            o, _ = simulate(net, w, exe, dump=True)
            for p in range(len(pics)):
                at = net.dump_addr - net.out_addr
                for i, (t, n, shape, c) in enumerate(net.dumps):
                    got = o[p, at:at + n].reshape(shape)[..., :c]; at += n; want = layers[p][t].reshape(got.shape)
                    if (got != want).any(): bad += 1; print(f"{exe} picture {p} layer {i} {net.stages[i].name} {net.stages[i].shape}: {(got != want).sum()} of {got.size} values differ")
        print(f"{len(pics)} pictures x {len(net.dumps)} layers x 2 memory models: " + ("all values identical to TensorFlow Lite" if not bad else f"{bad} layers differ"))
        net = compile_net(path); o, runs = simulate(net, w[:1])
        bad += (o[0, :net.out_channels] != ref[0]).any()
        c, act, by = runs[0]; macs = sum(s.macs for s in net.stages)
        print(f"one picture with the board's RAM chips: {c} clocks = {c / 50e3:.2f} ms at 50 MHz, {macs / 1e6:.2f} M multiplications, multipliers busy {act / c:.0%} of the time, {by / 1024:.0f} KB from RAM")
    else:
        d = pathlib.Path(a.photos); labels = json.loads((d / "labels.json").read_text()) if (d / "labels.json").exists() else {}
        names = sorted(p.name for p in d.glob("*.jpg"))[:a.n]
        pics = [np.asarray(ImageOps.exif_transpose(Image.open(d / n)).convert("RGB").resize((96, 96), Image.BILINEAR)) for n in names]
        w, back = zip(*map(to565, pics)); w = np.array(w); x = (np.array(back).astype(np.int16) - 128).astype(np.int8)
        net = compile_net(path); parts = np.array_split(np.arange(len(names)), a.jobs)
        with ThreadPoolExecutor(a.jobs) as ex: res = list(ex.map(lambda i: simulate(net, w[parts[i]], tag=str(i)), range(a.jobs)))
        o = np.concatenate([r[0] for r in res])[:, :net.out_channels]; runs = [c for r in res for c in r[1]]; ref, _ = reference(path, x)
        same = (o == ref).all(1); bad = int((~same).sum()); clk = np.array([r[0] for r in runs])
        print(f"{same.sum()} of {len(names)} photos: scores identical to TensorFlow Lite; {clk.min()} to {clk.max()} clocks per photo")
        if labels:
            say = o[:, 1] > o[:, 0]; y = np.array([labels[n] for n in names], bool)
            print(f"person / no person right on {(say == y).mean():.1%}  (people found {(say & y).sum()} of {y.sum()}, false alarms {(say & ~y).sum()} of {(~y).sum()})")
        (B / "photos.json").write_text(json.dumps({n: [int(v) for v in s] for n, s in zip(names, o)}))
    return 1 if bad else 0
if __name__ == "__main__": sys.exit(main())
