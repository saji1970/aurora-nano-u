"""lang.c against PyTorch, on every test sentence: check.py LANG_NET CLINC_JSON"""
import os, subprocess, sys, tempfile, torch
import data, evaluate
from net import *
net_file, clinc_file = sys.argv[1:3]
s = torch.load(net_file + ".pt", weights_only=False)
net = Net(s["net"]["vec"][4:-1].numpy(), s["net"]["tri"][:-1].numpy()); net.vec = s["net"]["vec"]; net.load_state_dict(s["net"]); net.eval()
with torch.no_grad():                       # the letter table is rounded to 8 bits in the file
    t = net.tri[:TRI]; q = t.abs().max() / 127; t.copy_((t / q).round() * q)
coder = Coder(s["words"])
lines = [l.split("\t")[1].strip() for f in ("dev.tsv", "test.tsv") for l in open(f) if l.strip() and l[0] != "#"] + [t for t, _, _ in data.clinc(clinc_file, "test")]
lines += ["", "   ", "Hello, World!", "it's  5:30 o'clock -- really?", "x" * 180, "a " * 90 + "end", "'''"]
exe = tempfile.mktemp()
subprocess.run(["cc", "-O2", "-Wall", "-Wextra", f'-DLANG_NET="{os.path.abspath(net_file)}"', "-fsanitize=address,undefined", "-o", exe, "check.c", "../sw/os/lang.c", "-lm"], check=True)
got = [l.split("\t") for l in subprocess.run([exe], input="\n".join(lines) + "\n", capture_output=True, text=True, check=True).stdout.splitlines()]
want = evaluate.run(net, coder, [data.words(l) for l in lines])
worst = max(abs(float(g[1]) - p) for g, (_, p, _) in zip(got, want)); other = sum(g[0] != k for g, (k, _, _) in zip(got, want))
spans = sum(data.words(g[2]) != data.words(l)[a:z + 1] for l, g, (_, _, (a, z)) in zip(lines, got, want) if len(data.words(l)) < 39 and a <= z)
print(f"{len(lines)} sentences: {other} with another answer, {spans} with another message, certainty differs by at most {worst:.4f}")
sys.exit(other > 0 or spans > 0 or worst > .002 or len(got) != len(lines))
