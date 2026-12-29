#!/usr/bin/env python3
"""Make a signed, bootable image of the built-in storage, or of an SD card, for the Aurora G1
rev 1 boot ROM.

mkboot.py OUT ADDR:FILE [ADDR:FILE ...] [--entry ADDR] [--root FSIMAGE] [--size nM]
          [--key KEY.pem] [--debug]
mkboot.py --header OUT ADDR:FILE ...     only the header and signature, for software that is
                                         already in RAM (boot pins = 2); it goes to 0x87FFE000

The entry point is the first file, or --entry ADDR. --debug opens the chip's debug port for as
long as this software runs. KEY.pem is the private key whose public half is in the boot ROM.

Sector 1, the header, all of it signed:
  "AURORAG2", u32 entry, u32 count (at most 10), u32 flags (bit 0: open the debug port), 12 zero bytes,
  count times { u32 load address, u32 first sector, u32 bytes, u32 0, SHA-256 of the file (32 bytes) }
Sector 2: the signature, RSA 3072 with SHA-256, PKCS #1 v1.5 (384 bytes, highest byte first)
Files from sector 3. Optional root file system as partition 1 (type 0x83) at 32 MB."""
import hashlib, os, struct, subprocess, sys
args = sys.argv[1:]
def option(name, default=None):
    if name not in args: return default
    i = args.index(name); v = args[i + 1]; del args[i:i + 2]; return v
def flag(name):
    if name in args: args.remove(name); return True
    return False
here = os.path.dirname(os.path.abspath(__file__))
root, entry, size = option("--root"), option("--entry"), option("--size", "0M")
key = option("--key", os.environ.get("BOOT_KEY") or os.path.join(here, "../build/boot-key.pem"))
only, debug = flag("--header"), flag("--debug")
size = int(size.rstrip("M")) << 20
out, entries = args[0], [a.split(":", 1) for a in args[1:]]
SEC, PART = 512, 65536
files, table, sector = bytearray(), b"", 3
for addr, path in entries:
    d = open(path, "rb").read()
    assert d, f"{path} is empty"
    table += struct.pack("<4I", int(addr, 0), sector, len(d), 0) + hashlib.sha256(d).digest()
    files += d + bytes(-len(d) % SEC)
    sector = 3 + len(files) // SEC
assert len(entries) <= 10 and sector <= PART, "too many or too large boot files"
hdr = b"AURORAG2" + struct.pack("<3I", int(entry or entries[0][0], 0), len(entries), debug) + bytes(12) + table
hdr += bytes(SEC - len(hdr))
sig = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key], input=hdr, stdout=subprocess.PIPE, check=True).stdout
assert len(sig) == 384
if only:
    open(out, "wb").write(hdr + sig); sys.exit()
img = bytearray(SEC) + hdr + sig + bytes(SEC - 384) + files
if root:
    fs = open(root, "rb").read()
    img += bytes(PART * SEC - len(img)) + fs + bytes(-len(fs) % SEC)
    img[446:462] = struct.pack("<8B2I", 0, 0, 0, 0, 0x83, 0, 0, 0, PART, (len(img) // SEC) - PART)
    img[510:512] = b"\x55\xAA"
img += bytes(max(0, size - len(img)))
open(out, "wb").write(img)
print(f"{out}: {len(img)} bytes, {len(entries)} signed boot file(s)" + (", debug port open" if debug else "") + (", root partition" if root else ""))
