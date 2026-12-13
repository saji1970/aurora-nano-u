#!/usr/bin/env python3
"""Wrap a position-independent flat binary (linked at 0x40) in a bFLT v4
header, the executable format no-MMU Linux loads (fs/binfmt_flat.c).
The program uses only pc-relative addressing, so it needs no relocations."""
import struct, sys
body = open(sys.argv[1], "rb").read()
total = 64 + len(body)
FLAT_FLAG_RAM = 0x1
hdr = b"bFLT" + struct.pack(">IIIIIIIIII", 4, 0x40, total, total, total, 16384,
                            total, 0, FLAT_FLAG_RAM, 0) + b"\0" * 20
assert len(hdr) == 64
open(sys.argv[2], "wb").write(hdr + body)
