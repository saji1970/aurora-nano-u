#!/usr/bin/env python3
"""bootkey.py KEY.pem OUT.hex [DEBUG]: the public half of the signing key for rtl/g1r1_key.sv, 96 words with the
lowest first, and one with the bit that keeps the debug port open.

KEY.pem is an RSA key of 3072 bits (exponent 65537), private or public. If it does not exist, a
new private key is made there: good for simulation and trials, not for chips that are sold.
Whoever has the private key can sign software for every chip made with this ROM. Keep it off
this (public) repository and off computers with internet access. See docs/secure-boot.md."""
import os, re, subprocess, sys
key, out = sys.argv[1:3]
def ssl(*a): return subprocess.run(["openssl", *a], check=True, capture_output=True, text=True).stdout
if not os.path.exists(key):
    os.umask(0o077)
    ssl("genpkey", "-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:3072", "-out", key)
    print(f"bootkey.py: made a new trial key, {key}", file=sys.stderr)
pub = [] if "PRIVATE" in open(key).read() else ["-pubin"]
n = int(re.search(r"Modulus=([0-9A-F]+)", ssl("rsa", *pub, "-in", key, "-noout", "-modulus"))[1], 16)
assert n.bit_length() == 3072, "the key must have 3072 bits"
assert "65537" in ssl("rsa", *pub, "-in", key, "-noout", "-text"), "the exponent must be 65537"
with open(out, "w") as f:
    for i in range(96): f.write(f"{n >> 32 * i & 0xFFFFFFFF:08x}\n")
    f.write(f"{int(sys.argv[3] if len(sys.argv) > 3 else 0) & 1:08x}\n")
