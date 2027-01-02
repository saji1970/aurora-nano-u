"""Turns the speech model (ONNX) into speech.net, the file that sw/os/speech.c reads.
Usage: convert.py MODEL_DIR OUT   (pip: onnx onnxruntime onnxsim numpy sentencepiece)

The model is the streaming Zipformer transducer "kws-zipformer-gigaspeech-3.3M" of the k2-fsa project
(Apache 2.0). Shapes are fixed here for one wearer, everything that does not depend on the sound is
worked out, and what is left becomes a short list of plain steps. Weights of matrix products and
convolutions become 8-bit numbers, one scale for each output."""
import collections, glob, struct, sys
import numpy as np, onnx, onnxruntime as ort
from onnx import helper, numpy_helper
from onnxsim import simplify

src, out = sys.argv[1:3]
pick = lambda n: [f for f in glob.glob(f"{src}/{n}-epoch-12-*left-64.onnx")][0]
OPS = "end linear conv matmul bin un copy where softmax reduce".split()
BIN = "Add Sub Mul Div Max Pow Equal LessOrEqual".split()
UN = "Exp Log Sigmoid Tanh Neg Abs SwooshL SwooshR".split()

blob = bytearray()                              # constants
def put(a):
    a = np.ascontiguousarray(a); blob.extend(bytes(-len(blob) % 8)); o = len(blob); blob.extend(a.tobytes()); return o
def quantise(w):
    """rows of weights -> offset of the 8-bit rows (padded to 8) and of their scales"""
    s = np.abs(w).max(1) / 127; s[s == 0] = 1
    q = np.round(w / s[:, None]).astype(np.int8)
    return put(q), put(s.astype(np.float32))

# ------------------------------------------------------------------ encoder
m = onnx.load(pick("encoder"))
size = {i.name: [q.dim_value or 1 for q in i.type.tensor_type.shape.dim] for i in m.graph.input}
m, ok = simplify(m, overwrite_input_shapes=size); assert ok
g = m.graph
inputs, outputs = [i.name for i in g.input], [o.name for o in g.output]
const = {i.name: numpy_helper.to_array(i) for i in g.initializer}
# every value once, for shapes and to recognise the activation function
mm = onnx.ModelProto(); mm.CopyFrom(m); del mm.graph.output[:]
names = [o for n in g.node for o in n.output]
mm.graph.output.extend(helper.make_empty_tensor_value_info(n) for n in names)
rng = np.random.default_rng(1)
feed = {n: (rng.normal(size=size[n]) * (3 if n == "x" else .3)).astype(np.float32) for n in inputs}
feed["processed_lens"] = np.array([100], np.int64)
so = ort.SessionOptions(); so.graph_optimization_level = ort.GraphOptimizationLevel.ORT_DISABLE_ALL; so.log_severity_level = 3
val = dict(zip(names, ort.InferenceSession(mm.SerializeToString(), so).run(None, feed))); val.update(feed)
# values that depend on no input are constants
for n in g.node:
    if all(i in const or not i for i in n.input):
        for o in n.output: const[o] = val[o]
val.update(const)
made = {o: n for n in g.node for o in n.output}
users = collections.defaultdict(list)
for n in g.node:
    for i in n.input: users[i].append(n)
# activation: log(1 + e^(x - o)) - 0.08 x - c, written in 10 to 16 nodes
swoosh = {}
for n in g.node:
    if n.op_type != "Mul" or not any(i in const and const[i].size == 1 and abs(float(const[i].ravel()[0]) - .08) < 1e-6 for i in n.input): continue
    x = [i for i in n.input if i not in const][0]
    s1 = [u for u in users[n.output[0]] if u.op_type == "Sub"][0]; s2 = users[s1.output[0]][0]
    assert s2.op_type == "Sub"
    y, v = val[s2.output[0]], val[x].astype(np.float64)
    for k, (o, c) in enumerate(((4, .035), (1, .313261687))):
        if np.abs(np.logaddexp(0, v - o) - .08 * v - c - y).max() < 1e-3: swoosh[s2.output[0]] = (x, 6 + k)
    assert s2.output[0] in swoosh
print(len(swoosh), "activations")

alias = {}                                      # reshaped values share their memory
def root(n):
    while n in alias: n = alias[n]
    return n
todo, steps = set(outputs), []                  # walk backwards: only what an output needs
for n in reversed(g.node):
    o = n.output[0]
    if o not in todo or o in const: continue
    if o in swoosh: todo.add(swoosh[o][0]); steps.append((None, n)); continue
    todo.update(i for i in n.input if i and i not in const); steps.append((n.op_type, n))
steps.reverse()

strides = lambda sh: [int(np.prod(sh[i + 1:])) for i in range(len(sh))]
def cast(sh, to):
    """strides of a value of shape sh when it is repeated to shape `to`"""
    sh = [1] * (len(to) - len(sh)) + list(sh); st = strides(sh)
    return [0 if a == 1 else s for a, s in zip(sh, st)]
def squeeze(dims, *sts):
    """joins neighbouring axes that lie in a row for every operand; exactly 4 axes come out"""
    ax = [[d, *s] for d, *s in zip(dims, *sts) if d != 1] or [[1] + [0] * len(sts)]
    r = [ax[0]]
    for a in ax[1:]:
        if all(p == a[0] * q for p, q in zip(r[-1][1:], a[1:])): r[-1] = [r[-1][0] * a[0], *a[1:]]
        else: r.append(a)
    assert len(r) <= 4, r
    r = [[1] + [0] * len(sts)] * (4 - len(r)) + r
    return [x for col in zip(*r) for x in col]

prog, touched = [], []                          # steps with names; which values each step reads and writes
def emit(op, outs, ins, *a): prog.append([op, outs, ins, [int(x) for x in a]])
attr = lambda n: {x.name: helper.get_attribute_value(x) for x in n.attribute}
macs = 0
for t, n in steps:
    o = n.output[0]; sh = val[o].shape; I = [i for i in n.input if i]
    if t is None: emit("un", [o], [swoosh[o][0]], swoosh[o][1], val[o].size)
    elif t in ("Reshape", "Unsqueeze", "Squeeze"): alias[o] = I[0]
    elif t == "Gemm":
        w, b = const[I[1]].T, const[I[2]]; q, s = quantise(w); r = len(val[I[0]])
        emit("linear", [o], [I[0]], r, w.shape[1], w.shape[0], q, s, put(np.broadcast_to(b, w.shape[0]).astype(np.float32))); macs += r * w.size
    elif t == "Conv":
        a, w = attr(n), const[I[1]]; two = w.ndim == 4; k = w.shape[2:] if two else (1, w.shape[2])
        st = a["strides"] if two else [1, a["strides"][0]]; p = a["pads"][:2] if two else [0, a["pads"][0]]
        ish = val[I[0]].shape; H, W = ish[2:] if two else (1, ish[2]); oh, ow = sh[2:] if two else (1, sh[2])
        assert a["group"] in (1, w.shape[0]) and (a["group"] == 1 or w.shape[1] == 1)
        q, s = quantise(w.reshape(len(w), -1))
        emit("conv", [o], [I[0]], a["group"] > 1, ish[1], H, W, w.shape[0], oh, ow, *k, *st, *p, q, s, put(const[I[2]].astype(np.float32))); macs += oh * ow * w.size
    elif t == "MatMul":
        A, B = val[I[0]].shape, val[I[1]].shape; assert A[:-2] == B[:-2]
        emit("matmul", [o], I, np.prod(A[:-2]), A[-2], A[-1], B[-1]); macs += int(np.prod(A[:-2])) * A[-2] * A[-1] * B[-1]
    elif t in BIN: emit("bin", [o], I, BIN.index(t), *squeeze(sh, *(cast(val[i].shape, sh) for i in I)))
    elif t in UN: emit("un", [o], I, UN.index(t), val[o].size)
    elif t == "Where": emit("where", [o], I, *squeeze(sh, *(cast(val[i].shape, sh) for i in I)))
    elif t == "Softmax": emit("softmax", [o], I, np.prod(sh[:-1]), sh[-1])
    elif t in ("Expand", "Tile"): emit("copy", [o], I[:1], 0, 0, *squeeze(sh, strides(sh), cast(val[I[0]].shape, sh)))
    elif t == "Transpose":
        p = attr(n)["perm"]; s = strides(val[I[0]].shape); emit("copy", [o], I, 0, 0, *squeeze(sh, strides(sh), [s[k] for k in p]))
    elif t == "Slice":
        ish = val[I[0]].shape; lo = [0] * len(ish); s = strides(ish); so_ = strides(sh)
        for i, ax in enumerate(const[I[3]] if len(I) > 3 else range(len(const[I[1]]))):
            step = int(const[I[4]][i]) if len(I) > 4 else 1; b = int(const[I[1]][i]); d = ish[ax]
            lo[ax] = min(max(b + d if b < 0 else b, 0), d if step > 0 else d - 1)
            s[ax] *= step
        emit("copy", [o], I[:1], 0, sum(l * q for l, q in zip(lo, strides(ish))), *squeeze(sh, so_, s))
    elif t == "Concat":
        ax, at, so_ = attr(n)["axis"], 0, strides(sh)
        for i in I:
            ish = val[i].shape; emit("copy", [o], [i], at * so_[ax], 0, *squeeze(ish, so_, strides(ish))); at += ish[ax]
    elif t.startswith("Reduce"):
        a = attr(n); axes = a.get("axes") or const[I[1]].tolist(); ish = val[I[0]].shape; axes = [x % len(ish) for x in axes]
        keep = [1 if k in axes else d for k, d in enumerate(ish)]
        emit("reduce", [o], I[:1], t == "ReduceMean", int(np.prod([ish[k] for k in axes])), val[o].size, *squeeze(ish, cast(keep, ish), strides(ish)))
    elif t == "GatherElements":                  # shifts each row by a fixed amount: a copy with another step
        (r, c), ix = val[I[0]].shape, const[I[1]]; d = int(ix[1, 0] - ix[0, 0]); assert attr(n)["axis"] == 1
        p = next((k for k in range(1, r) if ix[k, 0] == ix[0, 0]), r)                  # the same again for each head
        assert (ix == ix[0, 0] + d * (np.arange(r) % p)[:, None] + np.arange(ix.shape[1])).all()
        emit("copy", [o], I[:1], 0, ix[0, 0], *squeeze([r // p, p, sh[1]], [p * sh[1], sh[1], 1], [p * c, c + d, 1]))
    else: raise SystemExit("no step for " + t)
print(f"{len(prog)} steps, {macs / 1e6:.1f} million products for 0.32 s of sound")

# memory: constants in the blob; states and input first in the arena, the rest wherever it is free
where, top = {}, 0
up = lambda n: (n + 15) // 16 * 16
for i in inputs: where[i] = top; top += up(val[i].size)
fixed = top
last = {}
for k, (_, outs, ins, _) in enumerate(prog):
    for v in outs + ins: last[root(v)] = k
for o in outputs: last[root(o)] = len(prog)
live = []
for k, (_, outs, ins, _) in enumerate(prog):
    for v in outs:
        v = root(v)
        if v in where: continue
        live = [x for x in live if last[x[2]] >= k]
        need, at = up(val[v].size), fixed
        for lo, hi, _ in sorted(live):
            if at + need <= lo: break
            at = max(at, hi)
        live.append((at, at + need, v)); where[v] = at; top = max(top, at + need)
print(f"working memory {top * 4 / 1e3:.0f} kB, of it {fixed * 4 / 1e3:.0f} kB kept from chunk to chunk")
coff = {}
def place(v):
    """place of a value, in floats; constants are negative"""
    if v in const or root(v) in const:
        v = root(v)
        if v not in coff: coff[v] = put(const[v].astype(np.float32)) // 4
        return -1 - coff[v]
    return where[root(v)]
code = []
for op, outs, ins, a in prog: code += [OPS.index(op), 2 + len(outs) + len(ins) + len(a)] + [place(v) for v in outs + ins] + a
code += [0, 0]
# after a chunk: new states go back to the places of the old ones
back = [(where[root(o)], where[i], val[i].size) for o, i in zip(outputs[1:], inputs[1:])]
for (o, i) in zip(outputs[1:], inputs[1:]): assert val[o].shape == val[i].shape, (o, i)
assert inputs[-1] == "processed_lens"

# ------------------------------------------------------------------ decoder and joiner
def weights(f):
    g = onnx.load(pick(f)).graph; c = {i.name: numpy_helper.to_array(i) for i in g.initializer}
    return g, c
g, c = weights("decoder"); get = lambda s: [v for k, v in c.items() if k.endswith(s)][0]
emb, cw = get("embedding.weight"), get("conv.weight"); gemm = [n for n in g.node if n.op_type == "Gemm"][0]
pw, pb = c[gemm.input[1]], c[gemm.input[2]]; assert attr(gemm).get("transB") == 1
g, c = weights("joiner"); gemm = [n for n in g.node if n.op_type == "Gemm"][0]; jw, jb = c[gemm.input[1]], c[gemm.input[2]]
V, E, J = *emb.shape, jw.shape[1]; G = E // cw.shape[1]
print("decoder", emb.shape, cw.shape, pw.shape, "joiner", jw.shape)
dec = [V, E, J, G, put(emb.astype(np.float32)), put(cw.astype(np.float32)), *quantise(pw), put(pb.astype(np.float32)), *quantise(jw), put(jb.astype(np.float32))]
tok = [""] * V
for l in open(f"{src}/tokens.txt", encoding="utf-8"): w, i = l.split(); tok[int(i)] = w.replace("\u2581", " ")
import sentencepiece
sp = sentencepiece.SentencePieceProcessor(model_file=f"{src}/bpe.model")          # how common each piece is: to cut words as the model expects
assert max(len(t.encode()) for t in tok) < 12
toks = put(np.frombuffer(b"".join(t.encode().ljust(12, b"\0") + struct.pack("<f", sp.get_score(i)) for i, t in enumerate(tok)), np.uint8))

code, back = np.array(code, np.int32), np.array(back, np.int32)
pc, pb_ = put(code), put(back); blob.extend(bytes(-len(blob) % 8))
head = struct.pack("<4s7i", b"ASPK", 1, len(blob), top, pc, pb_, len(back), where[root(outputs[0])]) + struct.pack("<13i", toks, *dec) + struct.pack("<3i", where["x"], val[outputs[0]].shape[1], 0)
open(out, "wb").write(head.ljust(96, b"\0") + blob)
print(f"{out}: {(len(blob) + 96) / 1e6:.2f} MB")
