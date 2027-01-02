"""Builds speech.lm: which words follow which when people talk to their glasses. It tips the scales
when the recogniser can not decide by sound alone ("flip a coin" or "who have a corn").
Usage: wording.py MODEL_DIR CLINC_JSON OUT [SENTENCES]   (pip: sentencepiece)

The sentences are those that the language model was trained with (../lang/data.py), and CLINC150 (CC BY
3.0). They are counted in groups of up to four pieces of words, smoothed after Witten and Bell, and kept as
a table: a 32-bit mark for each group, its likelihood, and the weight of shorter groups behind it."""
import collections, json, math, os, random, re, struct, sys
import sentencepiece
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lang"))
import data
folder, clinc, out = sys.argv[1:4]; count = int(sys.argv[4]) if len(sys.argv) > 4 else 250000
ORDER, V, EOS, BOS = 4, 500, 0, 2                 # blank stands for the end, <unk> for the start
DIG = "zero one two three four five six seven eight nine".split()
TEN = "ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split(); TENS = "twenty thirty forty fifty sixty seventy eighty ninety".split()
def number(m):
    s = m.group()
    if len(s) > 2: return " ".join(DIG[int(c)] for c in s)
    n = int(s); return DIG[n] if n < 10 else TEN[n - 10] if n < 20 else TENS[n // 10 - 2] + (" " + DIG[n % 10] if n % 10 else "")
def clean(s):
    s = re.sub(r"\d+", lambda m: " " + number(m) + " ", s.lower().replace("+", " "))
    return re.sub(r"[^a-z' ]+", " ", s).split()
sp = sentencepiece.SentencePieceProcessor(model_file=os.path.join(folder, "bpe.model"))
memo = {}
def cut(w):
    if w not in memo: r = sp.encode(w.upper()); memo[w] = None if 2 in r else r
    return memo[w]
d = json.load(open(clinc)); crowd = [t for k in ("train", "oos_train") for t, _ in d[k]]
data.EXTRA = [data.words(t) for t in crowd if len(t) > 3]; data.R.seed(5); R = random.Random(5)
forbidden = {" ".join(data.words(l.split("\t")[1])) for f in ("dev.tsv", "test.tsv") for l in open(os.path.join(os.path.dirname(data.__file__), f)) if "\t" in l}
counts = [collections.Counter() for _ in range(ORDER + 1)]
n = 0
def add(ws, k=1):
    global n
    p = [cut(w) for w in ws]
    if not ws or None in p: return
    s = [BOS] * (ORDER - 1) + [x for q in p for x in q] + [EOS]; n += 1
    for i in range(ORDER - 1, len(s)):
        for o in range(1, ORDER + 1): counts[o][tuple(s[i - o + 1:i + 1])] += k
talk = [i for i in data.INTENTS if i != "none"]
for _ in range(count):
    ws = data.sentence(R.choice(talk) if R.random() < .93 else "none")[0]
    if " ".join(ws) not in forbidden: add(clean(" ".join(ws)))
for t in crowd: add(clean(t), 3)
print(n, "sentences,", [len(c) for c in counts[1:]], "groups")
# Witten and Bell: what was seen after a context shares with what was not
total, kinds = collections.Counter(), collections.Counter()
for o in range(1, ORDER + 1):
    for g, c in counts[o].items(): total[g[:-1]] += c; kinds[g[:-1]] += 1
def p(g):
    """likelihood of the last piece of g after the others"""
    if not g: return 1 / V
    h = g[:-1]; t, k = total.get(h, 0), kinds.get(h, 0)
    return (counts[len(g)].get(g, 0) + k * p(g[1:])) / (t + k) if t else p(g[1:])
q = lambda x: max(-127, round(8 * math.log(x)))
entry = {}
kept = {g for o in range(1, ORDER + 1) for g, c in counts[o].items() if c > (0, 0, 0, 2, 5)[o]}
for g in kept: entry.setdefault(g, [0, 0])[0] = q(p(g))
for h in {g[:-1] for g in kept if len(g) > 1}: entry.setdefault(h, [q(p(h)), 0])[1] = q(kinds[h] / (total[h] + kinds[h]))
def mark(g):
    h = 0x811C9DC5
    for x in (len(g), *g): h = ((h ^ x) * 0x01000193) & 0xFFFFFFFF; h ^= h >> 15
    return h
size = 1
while size < len(entry) * 1.3: size *= 2
key, val, clash = [0] * size, [0] * size, 0
seen = set()
for g, (a, b) in sorted(entry.items(), key=lambda e: len(e[0])):
    m = mark(g) or 1; clash += m in seen; 
    if m in seen: continue
    seen.add(m); i = m % size
    while key[i]: i = (i + 1) % size
    key[i] = m; val[i] = (a & 255) | (b & 255) << 8
with open(out, "wb") as f:
    f.write(struct.pack("<4s3I", b"ASLM", 1, size, ORDER)); f.write(struct.pack(f"<{size}I", *key)); f.write(struct.pack(f"<{size}H", *val))
print(f"{out}: {len(entry)} groups, {clash} lost, {os.path.getsize(out) / 1e6:.1f} MB")
