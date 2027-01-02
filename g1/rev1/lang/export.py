"""Writes the trained model as lang.net, the file that sw/os/lang.c reads."""
import struct
import numpy as np
from data import INTENTS
from net import *

def write(path, net, words, row, table):
    """header, words (hash and row), word vectors, letter vectors, then all other weights as float32"""
    seen = {}
    for w, r in zip(words, row): seen.setdefault(fnv(w.encode()), r)      # the more common word wins
    keys = np.array(sorted(seen), np.uint32); rows = np.array([seen[k] for k in keys.tolist()], np.uint16)
    tri = net.tri.detach().numpy()[:TRI]; tscale = np.abs(tri).max() / 127
    g = lambda t: t.detach().numpy().astype(np.float32).ravel()
    # The last row of the letter table fills up every word to 24 groups, and training changes it
    # too. So it adds 24 rows to every special token and known word, and 24 - n to n letters.
    fill = 24 * net.tri[TRI]
    f = [g(net.special[:3] + fill), g(fill), g(net.pos), g(net.inp.weight), g(net.inp.bias)]
    for b in net.blocks:
        for m in (b.n1, b.qkv, b.out, b.n2, b.up, b.down): f += [g(m.weight), g(m.bias)]
    for m in (net.norm, net.intent, net.span): f += [g(m.weight), g(m.bias)]
    f = np.concatenate(f)
    names = b"".join(n.encode().ljust(8, b"\0") for n in INTENTS).ljust(48 * 8, b"\0")
    head = struct.pack("<4s10I2f", b"ALNG", 3, D, HEADS, LAYERS, FF, MAXLEN, TRI, len(INTENTS), len(keys), len(table), 1 / 32, tscale)
    parts = [head.ljust(64, b"\0"), names, keys.tobytes(), rows.tobytes(), table.tobytes(), np.clip(np.round(tri / tscale), -127, 127).astype(np.int8).tobytes(), f.tobytes()]
    with open(path, "wb") as o:
        for p in parts: o.write(p + bytes(-len(p) % 8))
        print(f"{path}: {o.tell() / 1e6:.1f} MB, {len(f):,} numbers in the network, {len(table) * D + TRI * D:,} in the word and letter tables")
