"""Writes the same network and picture as C data for sw/cpu_baseline.c.
  cpu_baseline.py OUT.h      the expected scores are in the file too"""
import sys, pathlib, numpy as np
sys.path.insert(0, str(pathlib.Path(__file__).parent))
import tflite
from compile import read_tflite, quantize_multiplier, opt, limits
from check import model, to565, reference
yy, xx = np.mgrid[0:96, 0:96]
w, back = to565(np.stack([xx * 2, yy * 2, (xx + yy)], -1).astype(np.uint8)); x = (back.astype(np.int16) - 128).astype(np.int8)
ref, _ = reference(model(), x[None]); out = []; rows = []
arr = lambda t, n, v: out.append(f"static const {t} {n}[] __attribute__((aligned(8))) = {{{','.join(map(str, np.asarray(v).ravel().tolist()))}}};")
arr("int8_t", "picture", x)
for i, l in enumerate(read_tflite(model())):
    if l.op in ("RESHAPE", "SOFTMAX"): continue
    a, y = l.inp[0], l.out; dw = l.op in ("DEPTHWISE_CONV_2D", "AVERAGE_POOL_2D")
    if l.op == "FULLY_CONNECTED": H = W = Ho = Wo = k = s = 1; pt = pl = 0; Co, C = l.inp[1].shape; wt = l.inp[1].data; act = 0
    else:
        _, H, W, C = a.shape; _, Ho, Wo, Co = y.shape
        if l.op == "AVERAGE_POOL_2D": k, s, pt, pl, act = 3, 1, 0, 0, 0; wt = np.full((3, 3, C), 64, np.int8)
        else:
            o = opt(tflite.DepthwiseConv2DOptions if dw else tflite.Conv2DOptions, l.opt); wt = l.inp[1].data; k = wt.shape[1]; s = o.StrideH(); act = o.FusedActivationFunction()
            pt = max((Ho - 1) * s + k - H, 0) // 2; pl = max((Wo - 1) * s + k - W, 0) // 2; wt = wt[0] if dw else wt
    if l.op == "AVERAGE_POOL_2D": m = [quantize_multiplier(1 / (64 * 9))] * Co; b = np.zeros(Co, np.int64)
    else:
        ws = l.inp[1].scale; m = [quantize_multiplier(float(a.scale[0]) * float(ws[c if len(ws) > 1 else 0]) / float(y.scale[0])) for c in range(Co)]; b = l.inp[2].data
    b = b - a.zp * wt.astype(np.int64).sum(axis=(0, 1) if dw else tuple(range(1, wt.ndim)))
    lo, hi = limits(act, float(y.scale[0]), y.zp)
    arr("int8_t", f"w{i}", wt); arr("int32_t", f"b{i}", b); arr("int32_t", f"m{i}", [q[0] for q in m]); arr("int8_t", f"s{i}", [q[1] for q in m])
    rows.append(f"{{{int(l.op == 'FULLY_CONNECTED')},{int(dw)},{H},{W},{C},{Ho},{Wo},{Co},{k},{s},{pt},{pl},{a.zp},{y.zp},{lo},{hi},w{i},b{i},m{i},s{i}}}")
out.append("static const struct layer net[] = {\n  " + ",\n  ".join(rows) + "\n};")
arr("int8_t", "expected", ref[0])
open(sys.argv[1], "w").write("\n".join(out) + "\n")
