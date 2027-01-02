#!/usr/bin/env python3
"""quality.py CLINC_JSON: does the 8-bit model still give the same answers? Runs the host builds build/c0 (rev 1's
floating-point lang.c), c1 and c2 (8-bit) over the same sentences as rev1/lang/check.py."""
import importlib.util, pathlib, subprocess, sys
R = pathlib.Path(__file__).resolve().parents[3] / "rev1/lang"; B = pathlib.Path(__file__).resolve().parents[1] / "build"
sys.path.insert(0, str(R)); import data
tab = lambda f: [l.rstrip("\n").split("\t") for l in open(R / f) if l.strip() and l[0] != "#"]
sets = {"test.tsv": [(r[1].strip(), r[0]) for r in tab("test.tsv")], "dev.tsv": [(r[1].strip(), r[0]) for r in tab("dev.tsv")], "CLINC150 test": data.clinc(sys.argv[1], "test")}
run = lambda e, ls: [l.split("\t") for l in subprocess.run([str(B / e)], input="\n".join(ls) + "\n", capture_output=True, text=True, check=True, cwd=B.parent).stdout.splitlines()]
for name, s in sets.items():
    o = [run(e, [l for l, _ in s]) for e in ("c0", "c1", "c2")]
    right = [sum(a[0] == w for a, (_, w) in zip(x, s)) for x in o]
    print(f"{name}: {len(s)} sentences, best action right: float {right[0]}, 8-bit {right[1]}; other action than float: {sum(a[0] != b[0] for a, b in zip(o[0], o[1]))}, "
          f"other message: {sum(a[2] != b[2] for a, b in zip(o[0], o[1]))}, certainty differs by at most {max(abs(float(a[1]) - float(b[1])) for a, b in zip(o[0], o[1])):.3f}; the two 8-bit versions agree: {o[1] == o[2]}")
