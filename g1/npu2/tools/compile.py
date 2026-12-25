"""Turns an INT8 TensorFlow Lite network into a command list and weights for the
Aurora NPU2. Handles chains of convolution, depthwise convolution, average pool
and fully connected layers; the final softmax is left to the CPU.

compile_net(path) -> Net with .image (load at address 0), .list, .in_addr,
.out_addr, .out_bytes, .stages (one entry per layer).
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

def compile_net(path, dump=False, rgb565=True, rate_note=None):
    layers = read_tflite(path)
    cmds, blob, stages, dumps = [], bytearray(), [], []
    g8 = lambda c: (c + 7) // 8
    def cmd(op, w0=0, w1=0, w2=0, w3=0, ram=("abs", 0), count=0): cmds.append([op | w0, w1, w2, w3, ram, count])
    base = 0; first = True; inp = layers[0].inp[0]
    for l in layers:
        if l.op in ("RESHAPE", "SOFTMAX"): continue
        x, y = l.inp[0], l.out; sx, sy = float(x.scale[0]), float(y.scale[0])
        n = Net(); n.name = l.op
        if l.op == "FULLY_CONNECTED":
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
        axes = (0, 1) if dw else (1, 2, 3)
        bias = bias - x.zp * weights.astype(np.int64).sum(axis=axes)
        lo, hi = limits(act, sy, y.zp)
        assert l.op != "FULLY_CONNECTED" or min(q[1] for q in mult) > 0
        # -------- weights
        at = len(blob)
        for t in range(Go):
            for c in range(8 * t, 8 * t + 8):
                b, q = (int(bias[c]), mult[c][0]) if c < Co else (0, 0)
                assert -2**31 <= b < 2**31
                blob += struct.pack("<iI", b, q)
            blob += bytes(mult[c][1] if c < Co else 0 for c in range(8 * t, 8 * t + 8))
            if dw:
                e = np.zeros((k, k, 8), np.int8); p = weights[:, :, 8 * t:8 * t + 8]; e[:, :, :p.shape[2]] = p
            else:
                e = np.zeros((k, k, Gi, 8, 8), np.int8)      # ky, kx, input word, output channel, input channel
                p = weights[8 * t:8 * t + 8]
                f = np.zeros((8, k, k, Gi * 8), np.int8); f[:p.shape[0], :, :, :C] = p
                e = f.reshape(8, k, k, Gi, 8).transpose(1, 2, 3, 0, 4)
            blob += e.tobytes()
        assert k * k * (1 if dw else Gi) <= 32
        n.macs = Ho * Wo * k * k * (Co if dw else C * Co); n.entries = Ho * Wo * k * k * (Go if dw else Gi * Go)
        n.positions = Ho * Wo * Go; n.bytes = len(blob) - at; n.shape = (Ho, Wo, Co); n.k = k; stages.append(n)
        # -------- place the output at the other end of the picture memory
        osz = Ho * Wo * Go
        def conv(src, h, ho, dst, ptop):
            w0 = (lo & 255) << 8 | (hi & 255) << 16 | (y.zp & 255) << 24 | (x.zp & 255) << 32 | k << 40 | s << 44 | ptop << 48 | pl << 52 | (l.op == "FULLY_CONNECTED") << 5
            rs = W * Gi; start = (src - ptop * rs - pl * Gi) % WORDS
            cmd(4 if dw else 3, w0, W | h << 16 | Wo << 32 | ho << 48, Gi | Go << 8 | start << 16 | rs << 32 | (s * Gi) << 48,
                (s * rs) | dst << 16 | Go << 32, ("w", at))
        if first:
            first = False; isz = H * W * Gi; n.load_bytes = H * W * 2 if rgb565 else isz * 8
            if isz + osz <= WORDS: bands = [(0, Ho)]
            else:
                b = (WORDS - osz) // (W * Gi); per = (b - k + 1) // s + 1; bands = [(i, min(i + per, Ho)) for i in range(0, Ho, per)]
            for a, b in bands:                 # the input in bands of rows if it is too large
                r0 = max(a * s - pt, 0); r1 = min((b - 1) * s - pt + k, H); ptop = max(pt - a * s, 0)
                cmd(1, 16 if rgb565 else 0, w2=0, ram=("in", r0 * W * (2 if rgb565 else 8 * Gi)), count=(r1 - r0) * W * Gi)
                conv(0, r1 - r0, b - a, WORDS - osz + a * Wo * Go, ptop)
            base = WORDS - osz
        else:
            isz = H * W * Gi
            assert isz + osz <= WORDS, "layer does not fit the picture memory"
            nb = 0 if base > 0 and osz <= base else WORDS - osz
            assert nb + osz <= base or base + isz <= nb
            conv(base, H, Ho, nb, pt); base = nb
        if dump: cmd(2, w2=base << 16, ram=("dump", sum(d[1] for d in dumps)), count=osz); dumps.append((l.out.index, osz * 8, (Ho, Wo, Go * 8), Co))
        last = (osz, Co, y)
    cmd(2, w2=base << 16, ram=("out", 0), count=last[0]); cmd(0)
    r = Net(); al = lambda v: (v + 255) & ~255
    lsize = al(64 * len(cmds)); at = {"w": lsize, "in": al(lsize + len(blob)), "abs": 0}
    ins = H0 = inp.shape[1] * inp.shape[2] * (2 if rgb565 else 8 * g8(inp.shape[3]))
    at["out"] = al(at["in"] + ins); at["dump"] = at["out"] + al(last[0] * 8)
    lst = b"".join(struct.pack("<8Q", c[0], c[1], c[2], c[3], at[c[4][0]] + c[4][1], c[5], 0, 0) for c in cmds)
    r.image = (lst + bytes(lsize - len(lst)) + bytes(blob)); r.list = 0; r.in_addr = at["in"]; r.in_bytes = ins; r.out_addr = at["out"]
    r.out_bytes = last[0] * 8; r.out_channels = last[1]; r.out_q = (float(last[2].scale[0]), last[2].zp); r.stages = stages; r.dumps = dumps
    r.dump_addr = at["dump"]; r.weights = len(blob); r.in_q = (float(inp.scale[0]), inp.zp); r.in_shape = inp.shape; r.commands = len(cmds)
    return r
