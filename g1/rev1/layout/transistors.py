#!/usr/bin/env python3
"""transistors.py PDK NETLIST: transistor count of the chip, from the transistor-level netlists
(CDL) of IHP's cells and SRAM blocks and a netlist written by netlist.tcl."""
import collections, functools, glob, re, sys

pdk, netlist = sys.argv[1:3]
subckts = {}
for f in glob.glob(f"{pdk}/ihp-sg13g2/libs.ref/sg13g2_stdcell/cdl/*.cdl") + glob.glob(f"{pdk}/ihp-sg13g2/libs.ref/sg13g2_sram/cdl/*.cdl") + glob.glob(f"{pdk}/ihp-sg13g2/libs.ref/sg13g2_io/cdl/*.cdl"):
    text = re.sub(r"\n\+", " ", open(f).read())
    name = None
    for line in text.split("\n"):
        w = line.split()
        if not w: continue
        if w[0].lower() == ".subckt": name = w[1]; subckts[name] = []
        elif w[0].lower() == ".ends": name = None
        elif name: subckts[name].append(line)

subckts["aurora_keybit"] = ["X1 sg13g2_tiehi", "X2 sg13g2_tielo"]      # layout/keybit.py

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

seen = collections.Counter(line.rstrip("\n").split("\t")[1] for line in open(netlist) if not line.startswith("port "))
seen = {c: n for c, n in seen.items() if not re.match(r"sg13g2_(IOPad|Corner|Filler)|bondpad", c)}      # without the pads
total = {"cells": 0, "sram": 0}; flops = 0
for cell, n in seen.items():
    k = "sram" if cell.startswith("RM_") else "cells"
    total[k] += n * count(cell)
    if re.match(r"sg13g2_s?dfrb", cell): flops += n
    if k == "sram": print(f"{n:4d} x {cell}: {count(cell):,} transistors each")
print(f"cells {sum(n for c, n in seen.items() if not c.startswith('RM_')):,}, flip-flops {flops:,}")
print(f"transistors: cells {total['cells']:,} + SRAM {total['sram']:,} = {sum(total.values()):,}")
