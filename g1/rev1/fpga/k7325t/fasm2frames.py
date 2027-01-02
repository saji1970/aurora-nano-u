#!/usr/bin/env python3
"""prjxray's fasm2frames with a plain line reader: the fasm package's own parser needs hours for our 118 MB file."""
import re, runpy, sys
import fasm
from fasm.model import FasmLine, SetFasmFeature, ValueFormat
L = re.compile(r"^([^\s\[=]+)(?:\[(\d+)(?::(\d+))?\])?(?:\s*=\s*(\d+)?'([bhdo])([0-9a-fA-F_]+))?$")
BASE = {"b": 2, "h": 16, "d": 10, "o": 8}
def read(path):
    for n, line in enumerate(open(path), 1):
        line = line.split("#")[0].split("{")[0].strip()
        if not line: continue
        m = L.match(line)
        if not m: sys.exit(f"{path}:{n}: cannot read {line[:80]}")
        f, a, b, w, base, v = m.groups()
        if a is None: start = end = None
        elif b is None: start, end = int(a), None
        else: start, end = int(b), int(a)
        yield FasmLine(SetFasmFeature(f, start, end, int(v.replace("_", ""), BASE[base]) if v else 1, None), None, None)
fasm.parse_fasm_filename = read
sys.argv = sys.argv[1:]
runpy.run_path(sys.argv[0], run_name="__main__")
