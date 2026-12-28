#!/usr/bin/env python3
"""layout/early.py FAST.log TYP.log SLOW.log > PINS: how many delay cells every pin needs where
data comes too early in any corner (the logs of layout/early.tcl)"""
import math, sys
DELAY = .25, .36, .55                                  # ns of one sg13g2_dlygate4sd3_1: fast, typical, slow
SPARE = .06
early, cells = set(), {}
for log, delay in zip(sys.argv[1:], DELAY):
    for line in open(log, errors='ignore'):
        if not line.startswith('EARLY '): continue
        _, slack, pin = line.split(); slack = float(slack)
        if slack < 0: early.add(pin)
        cells[pin] = max(cells.get(pin, 0), math.ceil((SPARE - slack) / delay))
for pin in sorted(early): print(pin, cells[pin], sep='\t')
print(len(early), 'pins,', sum(cells[p] for p in early), 'delay cells', file=sys.stderr)
