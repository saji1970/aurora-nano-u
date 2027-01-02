"""Trains the model and writes lang.net. Usage: train.py SPACY_MD_DIR CLINC_JSON OUT [STEPS [LANG_NET_PT]]
LANG_NET_PT: weights of an earlier training to go on from
SPACY_MD_DIR: the unpacked en_core_web_md 3.8.0 (.../en_core_web_md-3.8.0/vocab)
pip: torch numpy msgpack wordfreq"""
import sys, time
import msgpack, numpy as np, torch, torch.nn.functional as F
from wordfreq import top_n_list
import data
from data import INTENTS, APART, R, sentence, typo, clinc
from net import *

vocab, clinc_file, out = sys.argv[1:4]
steps = int(sys.argv[4]) if len(sys.argv) > 4 else 5000
torch.manual_seed(1); np.random.seed(1); torch.set_num_threads(4)

# 1. word vectors: the 25,000 most used words, 300 numbers cut to 128 by PCA
vec = np.load(vocab + "/vectors"); rows = msgpack.unpack(open(vocab + "/key2row", "rb"), strict_map_key=False)
def hash64(w, seed=1):
    """MurmurHash64A, the name spaCy gives a word"""
    m, M, b = 0xC6A4A7935BD1E995, 2**64 - 1, w.encode()
    h = seed ^ (len(b) * m & M)
    for i in range(0, len(b) // 8 * 8, 8):
        k = int.from_bytes(b[i:i + 8], "little") * m & M; k = (k ^ k >> 47) * m & M
        h = (h ^ k) * m & M
    if len(b) % 8: h = (h ^ int.from_bytes(b[len(b) // 8 * 8:], "little")) * m & M
    h = (h ^ h >> 47) * m & M
    return h ^ h >> 47
top = [w for w in top_n_list("en", 40000) if all(c in "abcdefghijklmnopqrstuvwxyz'" for c in w)]
words, idx = [], []
for w in top:
    r = rows.get(hash64(w), -1)
    if r >= 0: words.append(w); idx.append(r)
    if len(words) == 25000: break
uniq, inv = np.unique(idx, return_inverse=True)
V = vec[uniq]; V = V / (np.linalg.norm(V, axis=1, keepdims=True) + 1e-6)
V = V - V.mean(0)
u, s, vt = np.linalg.svd(V[::1], full_matrices=False)
print(f"{len(words)} words, {len(uniq)} different vectors, PCA keeps {(s[:D]**2).sum() / (s**2).sum():.0%}")
V = V @ vt[:D].T; V /= V.std() * 3.2
Q = np.clip(np.round(V * 32), -127, 127).astype(np.int8)
E = (Q[inv] / 32).astype(np.float32)

# 2. letters: groups of three letters, taught to give about the vector of the word
tg = [trigrams(w) for w in words]
flat = torch.tensor([t for g in tg for t in g]); own = torch.tensor([i for i, g in enumerate(tg) for _ in g]); n = torch.tensor([len(g) for g in tg]).float()[:, None]
T = torch.zeros(TRI, D, requires_grad=True); opt = torch.optim.Adam([T], 1e-1); goal = torch.tensor(E)
w = 1 / (torch.arange(len(words)) + 200.) ** .5; w = (w / w.mean())[:, None]
for i in range(150):
    l = ((torch.zeros(len(words), D).index_add(0, own, T[flat]) / n - goal) ** 2 * w).mean() + 1e-5 * (T ** 2).mean()
    opt.zero_grad(); l.backward(); opt.step()
print(f"letters explain {1 - l.item() / (goal ** 2 * w).mean().item():.0%} of the word vectors")

# 3. sentences
coder = Coder(words); net = Net(E, T.detach().numpy(), .08)
net.vec = torch.cat([net.vec, torch.zeros(1, D)])
if len(sys.argv) > 5:
    old = torch.load(sys.argv[5], weights_only=False); assert old["words"] == words; net.load_state_dict(old["net"])
test = [l.rstrip("\n").split("\t") for l in [*open("dev.tsv"), *open("test.tsv")] if l.strip() and l[0] != "#"]
forbidden = {" ".join(w) for w in (data.words(t[1]) for t in test) if len(w) > 4}    # "stop" and "good morning" must be learned; evaluate.py counts them apart
rows = [(data.words(t), k, c) for t, k, c in clinc(clinc_file, "train")]
crowd = [r[:2] for r in rows if r[1]]
# An app brings its own sentences, which the model has never seen. So that the model's picture of a
# sentence is good for more than our own actions, it also learns to tell the classes of CLINC150
# apart. APART are left out of that: apps.py tests with them.
classes = sorted({c for _, _, c in rows if c} - set(APART)); side = [(w, classes.index(c)) for w, _, c in rows if c and c not in APART]
head2 = torch.nn.Linear(D, len(classes))
others = [c for c in crowd if c[1] == "none"]; ours = [c for c in crowd if c[1] != "none"]
data.EXTRA = [w for w, k in others if len(w) > 1]
often = [len(data.PATTERNS[k]) ** .5 for k in INTENTS[1:]]          # more ways to say it, more examples
def sample():
    r = R.random()
    if r < .18: w, k = R.choice(others); span = None
    elif r < .38:
        w, k = R.choice(ours); span = (3, len(w) - 1) if k == "note" and w[0] == "remind" else None
        if k in ("text", "myname", "timer", "note") and not span: return w, INTENTS.index(k), None    # where the message is, nobody has marked
    else:
        k = "none" if r < .44 else R.choices(INTENTS[1:], often)[0]; w, span = sentence(k)
        if " ".join(w) in forbidden: return sample()
    w = [typo(x) if R.random() < .04 else x for x in w]
    if span is None and len(w) > 3 and R.random() < .08: w.pop(R.randrange(len(w)))
    return w, INTENTS.index(k), span
opt = torch.optim.AdamW([{"params": [p for q, p in net.named_parameters() if q != "tri"] + [*head2.parameters()]}, {"params": [net.tri], "lr": 1e-4}], 1.5e-3, weight_decay=.02)
sched = torch.optim.lr_scheduler.OneCycleLR(opt, [1.5e-3, 1e-4], steps, pct_start=.08)
t0 = time.time()
for i in range(steps):
    b = [sample() for _ in range(160)]
    y = torch.tensor([x[1] for x in b]); sp = torch.tensor([x[2] or (-1, -1) for x in b]) + 1
    li, ls, _ = net(*coder([x[0] for x in b]))
    has = sp[:, 0] > 0
    loss = F.cross_entropy(li, y, label_smoothing=.05)
    if has.any(): loss = loss + .5 * (F.cross_entropy(ls[has, :, 0], sp[has, 0]) + F.cross_entropy(ls[has, :, 1], sp[has, 1]))
    c = [R.choice(side) for _ in range(64)]
    loss = loss + .2 * F.cross_entropy(head2(net(*coder([[typo(x) if R.random() < .04 else x for x in w] for w, _ in c]))[2] * 8), torch.tensor([k for _, k in c]))
    opt.zero_grad(); loss.backward(); torch.nn.utils.clip_grad_norm_(net.parameters(), 1.); opt.step(); sched.step()
    if i % 500 == 499: print(f"step {i + 1}, loss {loss.item():.3f}, {time.time() - t0:.0f} s", flush=True)

import export
export.write(out, net.eval(), words, inv, Q)
torch.save({"net": net.state_dict(), "words": words}, out + ".pt")
import evaluate
evaluate.report(net, coder, clinc_file)
