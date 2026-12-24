#!/usr/bin/env python3
"""Make a bootable SD card image for the Aurora G1 rev 1 boot ROM.

mkboot.py OUT ADDR:FILE [ADDR:FILE ...] [--root FSIMAGE]

The first file is the entry point. Boot table in sector 1, files from sector
2, optional root file system as partition 1 (type 0x83) at 32 MB."""
import struct, sys
args = sys.argv[1:]
root = None
if "--root" in args:
    i = args.index("--root"); root = open(args[i + 1], "rb").read(); del args[i:i + 2]
out, entries = args[0], [a.split(":", 1) for a in args[1:]]
SEC, PART = 512, 65536
img, table, sector = bytearray(2 * SEC), b"", 2
for addr, path in entries:
    d = open(path, "rb").read()
    table += struct.pack("<4I", int(addr, 0), sector, len(d), sum(d) & 0xFFFFFFFF)
    img += d + bytes(-len(d) % SEC)
    sector = len(img) // SEC
hdr = b"AURORAG1" + struct.pack("<2I", int(entries[0][0], 0), len(entries)) + table
assert len(hdr) <= SEC and sector <= PART, "too many or too large boot files"
img[SEC:SEC + len(hdr)] = hdr
if root:
    img += bytes(PART * SEC - len(img)) + root + bytes(-len(root) % SEC)
    img[446:462] = struct.pack("<8B2I", 0, 0, 0, 0, 0x83, 0, 0, 0, PART, (len(img) // SEC) - PART)
    img[510:512] = b"\x55\xAA"
open(out, "wb").write(img)
print(f"{out}: {len(img)} bytes, {len(entries)} boot file(s)" + (", root partition" if root else ""))
