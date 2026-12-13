#!/usr/bin/env python3
"""Prepare the LVS schematic so IHP's I/O cells compare as black boxes.

The sg13g2_io cells' GDS labels give their pins differently from the
library CDL (supply rails split into several labelled pieces, the substrate
as an unnamed pin, some rails without pins). The cells are foundry IP and
are not ours to verify, so they are compared as black boxes: this script
replaces their schematic subcircuits with empty ones that have the pins the
layout extraction found, and rewrites every I/O instance in the design
netlist to that pin order. The digital core and every connection to the
pads are still compared device by device.

Usage: lvs_blackbox_pads.py extracted.cir design.cdl cells.cdl... > out.cdl
"""
import re
import sys

IO = re.compile(r"^sg13g2_(IOPad\w*|Corner|Filler\d+)$")
ext, design, cells = sys.argv[1], sys.argv[2], sys.argv[3:]


def logical_lines(path):
    buf = ""
    for raw in open(path):
        line = raw.rstrip("\n")
        if line.startswith("+"):
            buf += " " + line[1:]
            continue
        if buf:
            yield buf
        buf = line
    if buf:
        yield buf


# pin lists of the I/O cells as the layout extraction sees them
lay_pins = {}
for line in logical_lines(ext):
    t = line.split()
    if t and t[0].upper() == ".SUBCKT" and IO.match(t[1]):
        lay_pins[t[1]] = [p.replace("\\", "") for p in t[2:]]

# library pin order of the I/O cells
lib_pins = {}
for f in cells:
    for line in logical_lines(f):
        t = line.split()
        if t and t[0].upper() == ".SUBCKT" and IO.match(t[1]):
            lib_pins[t[1]] = [p.lower() for p in t[2:]]

out = []
used = set()
for line in logical_lines(design):
    t = line.split()
    if t and t[0].upper().startswith("X") and IO.match(t[-1]) and t[-1] in lay_pins:
        cell = t[-1]
        used.add(cell)
        nets = dict(zip(lib_pins[cell], t[1:-1]))
        new = []
        for p in lay_pins[cell]:
            base = p.split("$")[0].lower()
            if base == "":                      # unnamed pin: the substrate, tied to VSS
                new.append(nets["vss"])
            else:
                new.append(nets[base])
        out.append(" ".join([t[0]] + new + [cell]))
    else:
        out.append(line)

# the I/O cell definitions from the library are dropped; empty boxes instead
for f in cells:
    skip = False
    for line in logical_lines(f):
        t = line.split()
        if t and t[0].upper() == ".SUBCKT":
            skip = bool(IO.match(t[1]))
        if not skip:
            out.append(line)
        if t and t[0].upper() == ".ENDS":
            skip = False

for cell in sorted(used):
    pins = ["\\" + p if p.startswith("$") else p for p in lay_pins[cell]]
    out.append(".SUBCKT %s %s" % (cell, " ".join(pins)))
    out.append(".ENDS")

print("\n".join(out))
