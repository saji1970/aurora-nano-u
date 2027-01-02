"""How well sentences reach the right app: apps.py LANG_NET_PT CLINC_JSON
20 classes of CLINC150 that the model never saw (data.APART) play 20 apps. Each brings its first 10
sentences as examples; its others, and sentences that belong to no app, are the wearer.
The limits are APP_SURE and APP_MAYBE of sw/os/main.c; a word shared with an example adds WORD."""
import sys, torch
import data
from data import APART, INTENTS
from net import *
SURE, MAYBE, WORD = .85, .72, .15
SMALL = set("a an the to of in on at for and or is are am was do does did can could would will i you me my your it this that what what's how please with be have has want need like tell give show get let know i'd i'm some something any anything there from up out find make go".split())     # as in sw/os/apps.c
s = torch.load(sys.argv[1], weights_only=False)
net = Net(s["net"]["vec"][4:-1].numpy(), s["net"]["tri"][:-1].numpy()); net.vec = s["net"]["vec"]; net.load_state_dict(s["net"]); net.eval()
coder = Coder(s["words"])
def sense(t):
    with torch.no_grad(): r = [net(*coder([data.words(x) for x in t[i:i + 256]])) for i in range(0, len(t), 256)]
    return torch.cat([x[2] for x in r]), torch.cat([x[0].softmax(-1) for x in r]).max(-1)
train = data.clinc(sys.argv[2], "train")
ex = [[t for t, _, c in train if c == a][:10] for a in APART]; E = torch.stack([sense(e)[0] for e in ex])
W = [{w for t in e for w in data.words(t)} - SMALL for e in ex]
for part in ("val", "test"):
    rows = [(t, APART.index(c) if c in APART else -1) for t, _, c in data.clinc(sys.argv[2], part)]
    v, (p, k) = sense([t for t, _ in rows]); d = torch.einsum("nd,aed->nae", v, E).amax(-1) + WORD * torch.tensor([[float(bool(set(data.words(t)) & w)) for w in W] for t, _ in rows]); best, who = d.max(-1); y = torch.tensor([a for _, a in rows])
    free = (k == 0) | (p < .8)                     # Aurora's own actions come first, as in understand()
    app, asks = free & (best >= SURE), free & (best < SURE) & (best >= MAYBE) & ((k == 0) | (p < .45)); mine = y >= 0; hit = who == y
    f = lambda m, of: f"{int(m.sum())} ({m.sum() / of.sum():.0%})"
    print(f"{part}: {int(mine.sum())} sentences for the 20 apps: right app {f(app & hit & mine, mine)}, right after asking {f(asks & hit & mine, mine)}, wrong app {f(app & ~hit & mine, mine)}, asks for the wrong one {f(asks & ~hit & mine, mine)}")
    print(f"{part}: {int((~mine).sum())} other sentences: taken by an app {f(app & ~mine, ~mine)}, asks {f(asks & ~mine, ~mine)}")
