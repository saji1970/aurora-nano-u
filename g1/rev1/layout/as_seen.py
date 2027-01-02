#!/usr/bin/env python3
"""layout/as_seen.py OUT FILES...: prints the files as synthesis sees them, for a simulation of the same design.

Synthesis leaves out everything between "translate_off" and "translate_on" comments, and a simulator does not.
CVA6 had a whole memory in such a place: every simulation was right and the gates were not. Files with such
parts are copied to OUT without them; a list file (.f) is copied with the new names in it."""
import os, re, sys
out = sys.argv[1]; os.makedirs(out, exist_ok=True)
OFF = re.compile(r"//\s*(pragma|synthesis|synopsys)\s+(translate|synthesis)_off\b"); ON = re.compile(r"//\s*(pragma|synthesis|synopsys)\s+(translate|synthesis)_on\b")
OFF2 = re.compile(OFF.pattern.replace("//", r"/\*")); ON2 = re.compile(ON.pattern.replace("//", r"/\*"))
def seen(name):
    lines = open(name, errors="replace").read().split("\n"); off = False; new = []
    for l in lines:
        if OFF.search(l) or OFF2.search(l): off = True
        new.append("" if off else l)
        if ON.search(l) or ON2.search(l): off = False
    if off: sys.exit(f"as_seen.py: {name}: translate_off without an end")
    if new == lines: return name
    to = os.path.join(out, re.sub(r"\W+", "_", os.path.dirname(name))[-60:] + "_" + os.path.basename(name))
    text = "\n".join(new)
    if not os.path.exists(to) or open(to).read() != text: open(to, "w").write(text)
    return to
n = 0
for f in sys.argv[2:]:
    if f.endswith(".f"):
        l = [seen(x) if x.endswith((".sv", ".v")) and not x.startswith(("+", "-")) else x for x in open(f).read().split("\n")]
        open(os.path.join(out, "cva6.f"), "w").write("\n".join(l))
    else: print(seen(f))
