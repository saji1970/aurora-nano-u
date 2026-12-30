#!/usr/bin/env python3
"""bootkey.py KEY.pem HEADER: the public half of the signing key for the boot ROM, as C.

KEY.pem is an RSA key of 3072 bits (exponent 65537), private or public. If it does not exist, a
new private key is made there: good for simulation and trials, not for chips that are sold.
Whoever has the private key can sign software for every chip made with this ROM. Keep it off
this (public) repository and off computers with internet access. See docs/secure-boot.md."""
import os, re, subprocess, sys
key, out = sys.argv[1:]
def ssl(*a): return subprocess.run(["openssl", *a], check=True, capture_output=True, text=True).stdout
if not os.path.exists(key):
    os.umask(0o077)
    ssl("genpkey", "-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:3072", "-out", key)
    print(f"bootkey.py: made a new trial key, {key}", file=sys.stderr)
pub = [] if "PRIVATE" in open(key).read() else ["-pubin"]
n = int(re.search(r"Modulus=([0-9A-F]+)", ssl("rsa", *pub, "-in", key, "-noout", "-modulus"))[1], 16)
assert n.bit_length() == 3072, "the key must have 3072 bits"
assert "65537" in ssl("rsa", *pub, "-in", key, "-noout", "-text"), "the exponent must be 65537"
words = [n >> 64 * i & (1 << 64) - 1 for i in range(48)]
with open(out, "w") as f:
    f.write(f"/* made by scripts/bootkey.py */\n#define KEY_INV 0x{-pow(n, -1, 1 << 64) % (1 << 64):016x}ull\nstatic const uint64_t key_n[48] = {{\n")
    for i in range(0, 48, 4): f.write("\t" + " ".join(f"0x{w:016x}," for w in words[i:i + 4]) + "\n")
    f.write("};\n")
