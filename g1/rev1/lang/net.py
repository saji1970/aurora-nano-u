"""The language model of Aurora OS: a small transformer that reads one sentence and gives the
wanted action, and where the message in it starts and ends.

A known word comes in as a fixed vector, learned by others from billions of words (Explosion
vectors, CC0), so words that never occur in our training sentences still mean something. An
unknown word, or one with a typing mistake, comes in as the sum of its groups of three letters."""
import numpy as np, torch, torch.nn as nn, torch.nn.functional as F
from data import INTENTS

D, HEADS, LAYERS, FF, MAXLEN, TRI = 128, 4, 3, 256, 40, 8192
CLS, NUM, LONGNUM, PAD = 0, 1, 2, 3          # special tokens; words start at 4

def fnv(b, h=0x811C9DC5):
    for c in b: h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF
    return h
def trigrams(w):
    s = ("<" + w[:22] + ">").encode()
    return [fnv(s[i:i + 3]) % TRI for i in range(len(s) - 2)]

class Block(nn.Module):
    def __init__(s, drop):
        super().__init__()
        s.n1, s.n2 = nn.LayerNorm(D), nn.LayerNorm(D)
        s.qkv, s.out, s.up, s.down, s.drop = nn.Linear(D, 3 * D), nn.Linear(D, D), nn.Linear(D, FF), nn.Linear(FF, D), nn.Dropout(drop)
    def forward(s, x, mask):
        b, n, _ = x.shape
        q, k, v = (t.view(b, n, HEADS, D // HEADS).transpose(1, 2) for t in s.qkv(s.n1(x)).chunk(3, -1))
        a = (q @ k.transpose(-1, -2) / (D // HEADS) ** .5).masked_fill(~mask[:, None, None], -1e9).softmax(-1)
        x = x + s.drop(s.out((a @ v).transpose(1, 2).reshape(b, n, D)))
        return x + s.drop(s.down(F.relu(s.up(s.n2(x)))))

class Net(nn.Module):
    def __init__(s, vectors, tri, drop=.15):
        super().__init__()
        s.register_buffer("vec", torch.cat([torch.zeros(4, D), torch.tensor(vectors)]))
        s.tri = nn.Parameter(torch.cat([torch.tensor(tri), torch.zeros(1, D)]))      # last row: filler, see export.py
        s.special, s.pos = nn.Parameter(torch.randn(4, D) * .3), nn.Parameter(torch.randn(MAXLEN, D) * .1)
        s.inp, s.blocks, s.norm = nn.Linear(D, D), nn.ModuleList(Block(drop) for _ in range(LAYERS)), nn.LayerNorm(D)
        s.intent, s.span, s.drop = nn.Linear(D, len(INTENTS)), nn.Linear(D, 2), nn.Dropout(drop)
    def forward(s, tok, tri, cnt):
        """tok B x N; tri B x N x 24, rows of the letter table; cnt = how many of them"""
        mask = tok != PAD
        e = s.vec[tok] + F.embedding(tri, s.tri).sum(2) / cnt.clamp(min=1)[..., None]
        e = e + F.embedding(tok.clamp(max=3), s.special) * (tok < 4)[..., None]
        if s.training: e = e + torch.randn_like(e) * .12          # words near the known ones mean about the same
        x = s.drop(s.inp(e) + s.pos[:tok.shape[1]])
        for b in s.blocks: x = b(x, mask)
        x = s.norm(x)
        return s.intent(x[:, 0]), s.span(x).masked_fill(~mask[..., None], -1e9), F.normalize(x[:, 0], dim=-1)

class Coder:
    def __init__(s, words): s.row = {w: i + 4 for i, w in enumerate(words)}
    def __call__(s, sents):
        sents = [w[:MAXLEN - 1] for w in sents]
        n = max(map(len, sents)) + 1
        tok = np.full((len(sents), n), PAD, np.int64); tri = np.full((len(sents), n, 24), TRI, np.int64); cnt = np.zeros((len(sents), n), np.float32)
        for i, w in enumerate(sents):
            tok[i, 0] = CLS
            for j, x in enumerate(w, 1):
                if any(c.isdigit() for c in x): tok[i, j] = LONGNUM if len(x) > 2 else NUM
                elif x in s.row: tok[i, j] = s.row[x]
                else:
                    tok[i, j] = 4 + len(s.row)           # an all-zero row; the letters follow
                    t = trigrams(x)[:24]; tri[i, j, :len(t)] = t; cnt[i, j] = len(t)
        return torch.tensor(tok), torch.tensor(tri), torch.tensor(cnt)
