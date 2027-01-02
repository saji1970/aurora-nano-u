#!/usr/bin/env python3
"""lang8.py LANG_NET LANG_C OUT: the language model of Aurora OS with 8-bit weights (OUT/lang8.net) and rev 1's
lang.c with the floating-point multiplications taken out (OUT/lang8.c). Rev 1's files are only read."""
import pathlib, struct, sys
import numpy as np
net, src, out = sys.argv[1], sys.argv[2], pathlib.Path(sys.argv[3]); out.mkdir(parents=True, exist_ok=True)
d = open(net, "rb").read(); h = struct.unpack("<4s10I", d[:44])
_, ver, D, heads, layers, FF, maxlen, tri, intents, words, rows = h; assert ver == 2
up = lambda n: (n + 7) & ~7
at = 64 + 128 + up(4 * words) + up(2 * words) + up(rows * D) + up(tri * D)
f = np.frombuffer(d[at:], np.float32); p = 0; parts = []
def plain(n):
    global p
    parts.append(f[p:p + n].tobytes()); p += n
def linear(i, o):
    global p
    w = f[p:p + i * o].reshape(o, i); b = f[p + i * o:p + i * o + o]; p += i * o + o
    s = np.abs(w).max(1) / 127
    parts.append(np.round(w / s[:, None]).astype(np.int8).tobytes() + s.astype(np.float32).tobytes() + b.tobytes())
plain(4 * D + maxlen * D); linear(D, D)
for _ in range(layers):
    plain(2 * D); linear(D, 3 * D); linear(D, D); plain(2 * D); linear(D, FF); linear(FF, D)
plain(2 * D); linear(D, intents); linear(D, 2)
end = b"".join(parts); end += bytes(-len(end) % 8)
(out / "lang8.net").write_bytes(d[:4] + struct.pack("<I", 3) + d[8:at] + end)
s = open(src).read()
a, b = s.index("/* y = W x + b for n words."), s.index("static const float *layernorm"); s = s[:a] + '#include "linear8.inc"\n' + s[b:]
def once(x, y):
    global s
    assert s.count(x) == 1, x
    s = s.replace(x, y)
once("h->version != 2", "h->version != 3"); once("if (size != e + UP8(4 * f))", f"if (f != {p} || size != e + {len(end)})")
(out / "lang8.c").write_text(s)
print(f"weights {len(d) - at:,} -> {len(end):,} bytes, whole file {len(d):,} -> {at + len(end):,}")
