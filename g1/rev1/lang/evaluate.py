"""How often the model is right, on sentences it was not trained on.
SURE and MAYBE are the limits in sw/os/main.c: below SURE it asks "Do you mean ...?", below MAYBE it says it did not understand."""
import collections, torch
import data
from data import INTENTS, clinc

SURE, MAYBE = .80, .45
ACTIONS = INTENTS[1:15]

def run(net, coder, sents):
    with torch.no_grad():
        a, b = [], []
        for i in range(0, len(sents), 256):
            li, ls, _ = net(*coder(sents[i:i + 256])); a.append(li.softmax(-1))
            b += [(int(s[1:len(w) + 1, 0].argmax()), int(s[1:len(w) + 1, 1].argmax())) if w else (0, 0) for s, w in zip(ls, sents[i:i + 256])]
    p, k = torch.cat(a).max(-1)
    return [(INTENTS[i], q, s) for i, q, s in zip(k.tolist(), p.tolist(), b)]

def grade(want, got, p):
    if got == "none" or p < MAYBE: return "right" if want == "none" else "not understood"
    return ("right" if got == want else "wrong") if p >= SURE else "asks, right" if got == want else "asks, wrong"

def ours(net, coder, name, show):
    rows = [l.rstrip("\n").split("\t") for l in open(name) if l.strip() and l[0] != "#"]
    res = run(net, coder, [data.words(r[1]) for r in rows]); c = collections.Counter(); short = collections.Counter(); m = [0, 0]
    for r, (k, p, (a, z)) in zip(rows, res):
        g = grade(r[0], k, p); (c if len(data.words(r[1])) > 4 else short)[g] += 1
        if show and g != "right": print(f"  {g}: {r[1]!r} is {r[0]}, model says {k} {p:.2f}")
        if len(r) > 2 and k == r[0]:
            got = " ".join(data.words(r[1])[a:z + 1]); m[1] += 1; m[0] += got == " ".join(data.words(r[2]))
            if show and got != " ".join(data.words(r[2])): print(f"  message: {r[1]!r}: {got!r}")
    print(f"{name}, {c.total()} sentences of 5 words or more:", dict(c), f"message exactly right {m[0]} of {m[1]}")
    print(f"  {short.total()} shorter ones, which the training may hold too:", dict(short))

def report(net, coder, clinc_file, show=True):
    for f in ("dev.tsv", "test.tsv"): ours(net, coder, f, show)
    for part in ("val", "test"):
        s = [r[:2] for r in clinc(clinc_file, part) if r[1]]; res = run(net, coder, [data.words(t) for t, _ in s])
        for name, pick in (("actions", lambda w: w in ACTIONS), ("small talk", lambda w: w != "none" and w not in ACTIONS), ("others", lambda w: w == "none")):
            c = collections.Counter(grade(w, k, p) for (_, w), (k, p, _) in zip(s, res) if pick(w))
            print(f"CLINC150 {part}, {name}:", dict(c))
