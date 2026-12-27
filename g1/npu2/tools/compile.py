"""Turns an INT8 TensorFlow Lite network into a command list and weights for the
Aurora NPU2. Handles chains of convolution, depthwise convolution, average pool
and fully connected layers; the final softmax is left to the CPU.

Pictures larger than the picture memory are worked on in bands of rows. Several
layers then run on one band before the next band is loaded, so that little has to
go through the RAM in between; the rows at the edge of a band are computed twice.

compile_net(path) -> Net with .image (load at address 0), .list, .in_addr,
.out_addr, .out_bytes, .stages (one entry per layer), .scratch (bytes of RAM behind
the output that the network uses).
"""
import math, struct
import numpy as np
import tflite

WORDS = 8192                                  # picture memory, 8 bytes each
OPS = {v: k for k, v in vars(tflite.BuiltinOperator).items() if isinstance(v, int)}

class Net: pass

def quantize_multiplier(m):
    f, e = math.frexp(m)
    q = int(round(f * (1 << 31)))
    if q == 1 << 31: q //= 2; e += 1
    if e < -31: q, e = 0, 0
    if e > 0: raise ValueError("multiplier above 1 is not supported")
    return q, -e

def read_tflite(path):
    m = tflite.Model.GetRootAsModel(open(path, "rb").read(), 0); g = m.Subgraphs(0)
    types = {tflite.TensorType.INT8: np.int8, tflite.TensorType.INT32: np.int32, tflite.TensorType.UINT8: np.uint8}
    def tensor(i):
        t = g.Tensors(i); q = t.Quantization(); b = m.Buffers(t.Buffer())
        r = Net(); r.index = i; r.shape = tuple(map(int, t.ShapeAsNumpy())) if t.ShapeLength() else ()
        r.scale = q.ScaleAsNumpy() if q and q.ScaleLength() else None
        r.zp = int(q.ZeroPoint(0)) if q and q.ZeroPointLength() else 0
        r.data = np.frombuffer(b.DataAsNumpy().tobytes(), types[t.Type()]).reshape(r.shape) if b.DataLength() else None
        return r
    layers = []
    for i in range(g.OperatorsLength()):
        o = g.Operators(i); c = m.OperatorCodes(o.OpcodeIndex())
        name = OPS[max(c.BuiltinCode(), c.DeprecatedBuiltinCode())]
        l = Net(); l.op = name; l.inp = [tensor(j) for j in o.InputsAsNumpy() if j >= 0]; l.out = tensor(o.Outputs(0)); l.opt = o.BuiltinOptions()
        layers.append(l)
    return layers

def opt(cls, o):
    x = cls(); x.Init(o.Bytes, o.Pos); return x

def limits(act, scale, zp):
    if act == tflite.ActivationFunctionType.NONE: return -128, 127
    lo = max(-128, zp)
    if act == tflite.ActivationFunctionType.RELU: return lo, 127
    if act == tflite.ActivationFunctionType.RELU6: return lo, min(127, zp + int(round(6 / scale)))
    raise ValueError("activation")

def read_layer(l, at, blob):
    """One network layer -> what the engine needs to know, weights appended to blob"""
    g8 = lambda c: (c + 7) // 8
    x, y = l.inp[0], l.out; sx, sy = float(x.scale[0]), float(y.scale[0])
    n = Net(); n.name = l.op; n.tensor = y.index; fc = l.op == "FULLY_CONNECTED"
    if fc:
        w = l.inp[1].data; H = W = Ho = Wo = 1; C = int(w.shape[1]); Co = int(w.shape[0]); k = s = 1; pt = pl = 0; dw = False
        weights = w.reshape(Co, 1, 1, C); act = opt(tflite.FullyConnectedOptions, l.opt).FusedActivationFunction()
    else:
        _, H, W, C = map(int, x.shape); _, Ho, Wo, Co = map(int, y.shape); dw = l.op != "CONV_2D"
        if l.op == "AVERAGE_POOL_2D":
            o = opt(tflite.Pool2DOptions, l.opt); k = o.FilterHeight(); s = o.StrideH() if Ho > 1 else 1
            assert o.FilterWidth() == k and o.Padding() == tflite.Padding.VALID and sx == sy and x.zp == y.zp
            weights = np.full((k, k, C), 64, np.int8)      # 64/64: keeps the first of the two roundings fine enough
        else:
            o = opt(tflite.DepthwiseConv2DOptions if dw else tflite.Conv2DOptions, l.opt); w = l.inp[1].data
            k = int(w.shape[1]); s = o.StrideH(); assert w.shape[2] == k and o.StrideW() == s and s <= 2
            weights = w[0] if dw else w
        act = o.FusedActivationFunction()
        same = o.Padding() == tflite.Padding.SAME
        pt = max((Ho - 1) * s + k - H, 0) // 2 if same else 0; pl = max((Wo - 1) * s + k - W, 0) // 2 if same else 0
    Gi, Go = g8(C), g8(Co)
    if l.op == "AVERAGE_POOL_2D":
        mult = [quantize_multiplier(1 / (64 * k * k))] * Co; bias = np.zeros(Co, np.int64)
        # sum/n - zero point + zero point: the bias takes the zero point out of the sum
    else:
        ws = l.inp[1].scale; mult = [quantize_multiplier(sx * float(ws[c if len(ws) > 1 else 0]) / sy) for c in range(Co)]
        bias = l.inp[2].data.astype(np.int64) if len(l.inp) > 2 else np.zeros(Co, np.int64)
    bias = bias - x.zp * weights.astype(np.int64).sum(axis=(0, 1) if dw else (1, 2, 3))
    lo, hi = limits(act, sy, y.zp)
    assert not fc or min(q[1] for q in mult) > 0
    assert k * k * (1 if dw else Gi) <= 32, "kernel too large"
    for t in range(Go):
        for c in range(8 * t, 8 * t + 8):
            b, q = (int(bias[c]), mult[c][0]) if c < Co else (0, 0)
            assert -2**31 <= b < 2**31
            blob += struct.pack("<iI", b, q)
        blob += bytes(mult[c][1] if c < Co else 0 for c in range(8 * t, 8 * t + 8))
        if dw:
            e = np.zeros((k, k, 8), np.int8); p = weights[:, :, 8 * t:8 * t + 8]; e[:, :, :p.shape[2]] = p
        else:
            p = weights[8 * t:8 * t + 8]
            f = np.zeros((8, k, k, Gi * 8), np.int8); f[:p.shape[0], :, :, :C] = p
            e = f.reshape(8, k, k, Gi, 8).transpose(1, 2, 3, 0, 4)      # ky, kx, input word, output channel, input channel
        blob += e.tobytes()
    n.macs = Ho * Wo * k * k * (Co if dw else C * Co); n.entries = Ho * Wo * k * k * (Go if dw else Gi * Go)
    n.positions = Ho * Wo * Go; n.bytes = len(blob) - at; n.shape = (Ho, Wo, Co); n.k = k; n.at = at
    n.s, n.pt, n.pl, n.dw, n.H, n.W, n.Ho, n.Wo, n.Gi, n.Go = s, pt, pl, dw, H, W, Ho, Wo, Gi, Go
    n.irow, n.orow = W * Gi, Wo * Go                       # words per row
    n.w0 = (4 if dw else 3) | fc << 5 | (lo & 255) << 8 | (hi & 255) << 16 | (y.zp & 255) << 24 | (x.zp & 255) << 32 | k << 40 | s << 44 | pl << 52
    n.out = y; n.co = Co
    return n

def in_rows(n, a, b):
    """input rows for output rows a..b, and how many rows of the border above are used"""
    return max(a * n.s - n.pt, 0), min((b - 1) * n.s - n.pt + n.k, n.H), max(n.pt - a * n.s, 0)

RAM_CLOCKS = 4.5                                           # clocks per 8 bytes, long bursts

def plan_group(group, src, dst, first, rgb565):
    """Run the layers of `group` one after the other on bands of rows. src, dst: where
    the first input and the last output are as a whole: "lo" or "hi" end of the picture
    memory, or "ram". Returns (clocks, bands), or None if it does not fit."""
    f, z = group[0], group[-1]
    lo, hi = 0, WORDS
    if src == "lo": lo += f.H * f.irow
    if src == "hi": hi -= f.H * f.irow
    if dst == "lo": lo += z.Ho * z.orow
    if dst == "hi": hi -= z.Ho * z.orow
    if lo > hi: return None
    best = None
    for per in sorted({z.Ho} | {-(-z.Ho // d) for d in range(2, z.Ho + 1)}, reverse=True):
        clocks = 0; bands = []
        for a in range(0, z.Ho, per):
            rows = [(a, min(a + per, z.Ho))]
            for n in reversed(group): r0, r1, _ = in_rows(n, *rows[0]); rows.insert(0, (r0, r1))
            # sizes of the pieces that lie in the free part
            size = [(rows[0][1] - rows[0][0]) * f.irow if src == "ram" else 0] + [(rows[i + 1][1] - rows[i + 1][0]) * n.orow for i, n in enumerate(group)]
            stored = size[-1] if dst == "ram" else 0
            size[-1] = stored
            if any(size[i] + size[i + 1] > hi - lo for i in range(len(group))): break
            clocks += (size[0] * (max(1, RAM_CLOCKS / 4) if first and rgb565 else RAM_CLOCKS)) + stored * RAM_CLOCKS + 60
            for i, n in enumerate(group):
                work = (rows[i + 1][1] - rows[i + 1][0]) * n.Wo * n.Go * max(4, n.k ** 2 * (1 if n.dw else n.Gi))     # 4: scaling the results
                clocks += max(work, n.bytes / 8 * RAM_CLOCKS) + n.bytes / 8 / n.Go * RAM_CLOCKS + 60
            bands.append((rows, size))
        else:
            if best is None or clocks < best[0]: best = (clocks, bands, lo, hi)
    return best

def plan(stages, rgb565, longest):
    """Cheapest way through the network: which layers run together, and where the
    pictures between the groups are kept"""
    best = {(0, "ram"): (0, None)}
    for i in range(len(stages)):
        for src in ("ram", "lo", "hi"):
            if (i, src) not in best: continue
            for j in range(i + 1, min(i + longest, len(stages)) + 1):
                for dst in ("lo", "hi", "ram"):
                    if src == dst != "ram": continue
                    p = plan_group(stages[i:j], src, dst, i == 0, rgb565)
                    if p and ((j, dst) not in best or best[i, src][0] + p[0] < best[j, dst][0]): best[j, dst] = (best[i, src][0] + p[0], (i, src, p))
    end = min(((v[0], k) for k, v in best.items() if k[0] == len(stages)), default=None)
    assert end, "a layer does not fit the picture memory"
    way, key = [], end[1]
    while key[0]:
        _, (i, src, p) = best[key]; way.insert(0, (i, key[0], src, key[1], p)); key = (i, src)
    return end[0], way

def compile_net(path, dump=False, rgb565=True):
    """dump: every layer on its own, all outputs stored, for tests"""
    layers = [l for l in read_tflite(path) if l.op not in ("RESHAPE", "SOFTMAX")]
    cmds, blob, dumps = [], bytearray(), []
    stages = [read_layer(l, len(blob), blob) for l in layers]
    inp = layers[0].inp[0]; z = stages[-1]; out_words = z.Ho * z.orow
    def cmd(w0, w1=0, w2=0, w3=0, ram=("abs", 0), count=0): cmds.append([w0, w1, w2, w3, ram, count])
    clocks, way = plan(stages, rgb565, 1 if dump else 8)
    scratch = [0, 0]; turn = 0; here = ("in", 0)
    for i, j, src, dst, (_, bands, lo, hi) in way:
        group = stages[i:j]; f, e = group[0], group[-1]; whole = e.Ho * e.orow
        if dst == "ram":
            if dump: there = ("dump", sum(d[1] for d in dumps))
            elif j == len(stages): there = ("out", 0)
            else: turn ^= 1; scratch[turn] = max(scratch[turn], whole * 8); there = (f"scratch{turn}", 0)
        src_at = {"lo": 0, "hi": WORDS - f.H * f.irow}.get(src); dst_at = {"lo": 0, "hi": WORDS - whole}.get(dst)
        for rows, size in bands:
            place = [lo if q % 2 == 0 else hi - size[q] for q in range(len(size))]
            if src == "ram":
                rgb = i == 0 and rgb565
                cmd(1 | rgb << 4, w2=place[0] << 16, ram=(here[0], here[1] + rows[0][0] * f.irow * (2 if rgb else 8)), count=size[0])
            for q, n in enumerate(group):
                a, b = rows[q + 1]; r0, r1, ptop = in_rows(n, a, b)
                at = place[q] if q or src == "ram" else src_at + r0 * n.irow
                to = place[q + 1] if q + 1 < len(group) or dst == "ram" else dst_at + a * n.orow
                assert r0 == rows[q][0] and r1 == rows[q][1]
                cmd(n.w0 | ptop << 48, n.W | (r1 - r0) << 16 | n.Wo << 32 | (b - a) << 48,
                    n.Gi | n.Go << 8 | (at - ptop * n.irow - n.pl * n.Gi) % WORDS << 16 | n.irow << 32 | (n.s * n.Gi) << 48,
                    (n.s * n.irow) | to << 16 | n.Go << 32, ("w", n.at))
            if dst == "ram": cmd(2, w2=place[-1] << 16, ram=(there[0], there[1] + rows[-1][0] * e.orow * 8), count=size[-1])
        if dst == "ram": here = there
        if dump:
            if dst != "ram": cmd(2, w2=dst_at << 16, ram=("dump", sum(d[1] for d in dumps)), count=whole)
            dumps.append((e.tensor, whole * 8, (e.Ho, e.Wo, e.Go * 8), e.co))
        if j == len(stages) and (dump or dst != "ram"):
            if dst == "ram": cmd(1, ram=there, count=whole); dst_at = 0
            cmd(2, w2=dst_at << 16, ram=("out", 0), count=whole)
    cmd(0)
    r = Net(); al = lambda v: (v + 255) & ~255
    lsize = al(64 * len(cmds)); at = {"w": lsize, "in": al(lsize + len(blob)), "abs": 0}
    ins = inp.shape[1] * inp.shape[2] * (2 if rgb565 else 8 * ((inp.shape[3] + 7) // 8))
    at["out"] = al(at["in"] + ins); at["scratch0"] = al(at["out"] + out_words * 8); at["scratch1"] = al(at["scratch0"] + scratch[0])
    at["dump"] = at["scratch0"]; r.end = al(at["scratch1"] + scratch[1])
    lst = b"".join(struct.pack("<8Q", c[0], c[1], c[2], c[3], at[c[4][0]] + c[4][1], c[5], 0, 0) for c in cmds)
    r.image = (lst + bytes(lsize - len(lst)) + bytes(blob)); r.list = 0; r.in_addr = at["in"]; r.in_bytes = ins; r.out_addr = at["out"]
    r.out_bytes = out_words * 8; r.out_channels = z.co; r.out_q = (float(z.out.scale[0]), z.out.zp); r.stages = stages; r.dumps = dumps
    r.dump_addr = at["dump"]; r.weights = len(blob); r.in_q = (float(inp.scale[0]), inp.zp); r.in_shape = inp.shape; r.commands = len(cmds)
    stages[0].load_bytes = ins
    r.way = way; r.clocks = clocks; r.scratch = r.end - at["scratch0"]
    return r
