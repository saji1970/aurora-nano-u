#!/usr/bin/env python3
"""Make a bootable image of the built-in storage, or of an SD card, for the Aurora G1 rev 1 boot ROM.

mkboot.py OUT ADDR:FILE [ADDR:FILE ...] [--entry ADDR] [--root FSIMAGE] [--size nM]

The entry point is the first file, or --entry ADDR. Boot table in sector 1, files from sector
2, optional root file system as partition 1 (type 0x83) at 32 MB."""
import struct, sys
args = sys.argv[1:]
root = None
if "--root" in args:
    i = args.index("--root"); root = open(args[i + 1], "rb").read(); del args[i:i + 2]
entry = None
if "--entry" in args:
    i = args.index("--entry"); entry = int(args[i + 1], 0); del args[i:i + 2]
size = 0
if "--size" in args:
    i = args.index("--size"); size = int(args[i + 1].rstrip("M")) << 20; del args[i:i + 2]
out, entries = args[0], [a.split(":", 1) for a in args[1:]]
SEC, PART = 512, 65536
img, table, sector = bytearray(2 * SEC), b"", 2
for addr, path in entries:
    d = open(path, "rb").read()
    total = sum(memoryview(d + bytes(-len(d) % 8)).cast("Q")) & (1 << 64) - 1
    table += struct.pack("<4I", int(addr, 0), sector, len(d), (total + (total >> 32)) & 0xFFFFFFFF)
    img += d + bytes(-len(d) % SEC)
    sector = len(img) // SEC
hdr = b"AURORAG1" + struct.pack("<2I", entry or int(entries[0][0], 0), len(entries)) + table
assert len(hdr) <= SEC and sector <= PART, "too many or too large boot files"
img[SEC:SEC + len(hdr)] = hdr
if root:
    img += bytes(PART * SEC - len(img)) + root + bytes(-len(root) % SEC)
    img[446:462] = struct.pack("<8B2I", 0, 0, 0, 0, 0x83, 0, 0, 0, PART, (len(img) // SEC) - PART)
    img[510:512] = b"\x55\xAA"
img += bytes(max(0, size - len(img)))
open(out, "wb").write(img)
print(f"{out}: {len(img)} bytes, {len(entries)} boot file(s)" + (", root partition" if root else ""))
