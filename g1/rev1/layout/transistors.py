#!/usr/bin/env python3
"""transistors.py PDK SYNTH_STAT: transistor count of the chip, from the transistor-level
netlists (CDL) of IHP's cells and SRAM blocks and the cell counts of the synthesis report."""
import functools, re, sys

pdk, stat = sys.argv[1:3]
subckts = {}
import glob
for f in glob.glob(f"{pdk}/ihp-sg13g2/libs.ref/sg13g2_stdcell/cdl/*.cdl") + glob.glob(f"{pdk}/ihp-sg13g2/libs.ref/sg13g2_sram/cdl/*.cdl"):
    text = re.sub(r"\n\+", " ", open(f).read())
    name = None
    for line in text.split("\n"):
        w = line.split()
        if not w: continue
        if w[0].lower() == ".subckt": name = w[1]; subckts[name] = []
        elif w[0].lower() == ".ends": name = None
        elif name: subckts[name].append(line)

@functools.lru_cache(None)
def count(name):
    n = 0
    for line in subckts[name]:
        w = [x for x in line.split() if x != "/"]
        if w[0][0] in "Mm": n += int(float(dict(p.split("=", 1) for p in w if "=" in p).get("m", "1")))
        elif w[0][0] in "Xx":
            plain = [x for x in w[1:] if "=" not in x]
            ref = plain[-1]
            if ref in subckts: n += count(ref)
            elif "mos" in ref: n += 1
    return n

text = open(stat).read()
text = text[text.rindex("design hierarchy"):]
total = {"cells": 0, "sram": 0}; flops = 0
rows = re.findall(r"^\s+(\d+)\s+\S+\s+(?:\d+|-)\s+\S+\s+\\?((?:sg13g2|RM_IHPSG13)_\w+)\s*$", text, re.M)
seen = {}
for n, cell in rows: seen[cell] = max(int(n), seen.get(cell, 0))
for cell, n in seen.items():
    k = "sram" if cell.startswith("RM_") else "cells"
    total[k] += n * count(cell)
    if re.match(r"sg13g2_(s?dfrb|s?dfr|dl[hl])", cell): flops += n
    if k == "sram": print(f"{n:4d} x {cell}: {count(cell):,} transistors each")
print(f"cells {sum(n for c, n in seen.items() if not c.startswith('RM_')):,}, flip-flops {flops:,}")
print(f"transistors: cells {total['cells']:,} + SRAM {total['sram']:,} = {sum(total.values()):,}")
