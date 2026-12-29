#!/usr/bin/env python3
"""boot_test.py: the boot ROM's own work, on the simulated chip. Run by `make boot-test`.
Good and forged software from every source, and RAM chips that need other delay settings.
Four simulations run at a time. The checks of the signature use the fast model of the RAM; those
of the delay settings use the RAM chips' pins. About six minutes together."""
import concurrent.futures, os, re, subprocess, sys

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../build"))
D = "boot-test"; os.makedirs(D, exist_ok=True)
def sh(*a, **k): subprocess.run(a, check=True, stdout=subprocess.DEVNULL, **k)
def mk(out, kind, *a): sh(sys.executable, "../scripts/mkboot.py", *([kind] if kind == "--header" else []), f"{D}/{out}", *a)
def put(out, data): open(f"{D}/{out}", "wb").write(data)
def flip(data, at, bit=0): d = bytearray(data); d[at] ^= 1 << bit; return bytes(d)
P = "0x80000000:hello.bin"

if not os.path.exists(f"{D}/other.pem"): sh("openssl", "genpkey", "-algorithm", "RSA", "-pkeyopt", "rsa_keygen_bits:3072", "-out", f"{D}/other.pem", stderr=subprocess.DEVNULL)
mk("good.sig", "--header", P); mk("debug.sig", "--header", P, "--debug")
mk("other.sig", "--header", P, "--key", f"{D}/other.pem")
good = open(f"{D}/good.sig", "rb").read(); prog = open("hello.bin", "rb").read()
n = int(re.search(r"Modulus=(\w+)", subprocess.run(["openssl", "rsa", "-in", os.environ.get("BOOT_KEY", "boot-key.pem"), "-noout", "-modulus"], capture_output=True, text=True).stdout)[1], 16)
put("changed.bin", flip(prog, len(prog) - 3, 5))
put("entry.sig", flip(good, 8, 4))                                     # another entry address
put("open.sig", flip(good, 16))                                        # "open the debug port" added
put("sig.sig", flip(good, 512 + 383)); put("zero.sig", good[:512] + bytes(384))
put("big.sig", good[:512] + (int.from_bytes(good[512:], "big") + n).to_bytes(385, "big")[-384:])   # s + n: the same number mod n
put("one.sig", good[:512] + bytes(383) + b"\1")
mk("good.img", "--image", P, "--size", "1M")
img = open(f"{D}/good.img", "rb").read()
put("bad.img", flip(img, 3 * 512 + 40)); put("table.img", flip(img, 512 + 33))
put("v1.img", img[:512] + b"AURORAG1" + img[520:])                     # an unsigned image of the old format
# files of awkward lengths, for the padding of the hash, and one that starts the program last
for k in (0, 1, 55, 56, 63, 64, 65, 119, 120, 4097): put(f"l{k}.bin", bytes((7 * i + k) & 255 for i in range(k)))
mk("lengths.img", "--image", P, *[f"{0x81000000 + 0x10000 * i:#x}:{D}/l{k}.bin" for i, k in enumerate((0, 1, 55, 56, 63, 64, 65, 119, 120))], "--size", "1M")
mk("long.img", "--image", P, f"0x81000000:{D}/l4097.bin", "--size", "1M")

RAM = lambda sig, prog="hello.bin": ["--strap", "2", "--load", "0x80000000", prog, "--load", "0x87FFE000", f"{D}/{sig}"]
HI = r"HELLO lock 00000002 then 00000002"
E7, E6 = r"error 00000007", r"error 00000006"
cases = [  # name, arguments, must appear, must not appear
    ("signed program in RAM", RAM("good.sig"), HI, "boot: error"),
    ("signed with leave to debug", RAM("debug.sig"), "HELLO lock 00000003 then 00000003", "boot: error"),
    ("changed program", RAM("good.sig", f"{D}/changed.bin"), E6, "HELLO"),
    ("changed entry address", RAM("entry.sig"), E7, "HELLO"),
    ("debug permission added", RAM("open.sig"), E7, "HELLO"),
    ("signed with another key", RAM("other.sig"), E7, "HELLO"),
    ("changed signature", RAM("sig.sig"), E7, "HELLO"),
    ("signature 0", RAM("zero.sig"), E7, "HELLO"),
    ("signature 1", RAM("one.sig"), E7, "HELLO"),
    ("signature + key", RAM("big.sig"), E7, "HELLO"),
    ("no header", ["--strap", "2", "--load", "0x80000000", "hello.bin"], r"error 00000003", "HELLO"),
    ("built-in storage", ["--emmc", f"{D}/good.img"], HI, "boot: error"),
    ("SD card", ["--strap", "1", "--emmc-blank", "64", "--sd", f"{D}/good.img"], HI, "boot: error"),
    ("changed storage, good SD card", ["--emmc", f"{D}/bad.img", "--sd", f"{D}/good.img"], E6 + r"[^$]*SD card[^$]*" + HI, "zzz"),
    ("changed header on storage, no SD card", ["--emmc", f"{D}/table.img"], E7, "HELLO"),
    ("old unsigned format", ["--emmc", f"{D}/v1.img"], r"error 00000003", "HELLO"),
    ("files of 0 to 120 bytes", ["--emmc", f"{D}/lengths.img"], HI, "boot: error"),
    ("file of 4,097 bytes", ["--emmc", f"{D}/long.img"], HI, "boot: error"),
    # delay settings lo..hi work; expected: the middle of them, or next to it
    ("RAM delays: usual chip", RAM("good.sig"), r"delays 00000c0c rows c00f000f", "zzz"),
    ("RAM delays: slow, hot chip", RAM("good.sig") + ["+ram_w_lo=2", "+ram_w_hi=9", "+ram_r_lo=3", "+ram_r_hi=8"], r"delays 00000505 rows c0080006", "zzz"),
    ("RAM delays: fast, cold chip", RAM("good.sig") + ["+ram_w_lo=14", "+ram_w_hi=31", "+ram_r_lo=11", "+ram_r_hi=30"], r"delays 00001614 rows c0120014", "zzz"),
    ("RAM delays: the two differ a lot", RAM("good.sig") + ["+ram_w_lo=6", "+ram_w_hi=16", "+ram_r_lo=16", "+ram_r_hi=26"], r"delays 00000b15 rows c00b000b", "zzz"),
    ("RAM answers late", RAM("good.sig") + ["--ram-delay", "1"], HI, "boot: error"),
    ("RAM without a working setting", RAM("good.sig") + ["+ram_w_lo=40", "+ram_w_hi=41"], None, "HELLO"),
]
def run(c):
    name, args, want, never = c
    log = f"{D}/{re.sub(r'[^a-z0-9]+', '-', name.lower())}.log"
    with open(log, "w") as f: subprocess.run(["./g1r1sim" if name.startswith("RAM") else "./g1r1sim-fast", *args, "--no-usb", "--no-modem", "--max-cycles", "6000000"], stdout=f, stderr=subprocess.STDOUT)
    o = open(log, errors="replace").read()
    ok = (want is None or re.search(want, o)) and not re.search(never, o) and (want is None or " 0 rules broken\n" in o or not name.startswith("RAM"))
    return name, ok, log
bad = 0
with concurrent.futures.ThreadPoolExecutor(4) as ex:
    for name, ok, log in ex.map(run, [c for c in cases if not sys.argv[1:] or re.search(sys.argv[1], c[0])]):
        print(("ok    " if ok else "FAIL  ") + name + ("" if ok else f", see build/{log}"), flush=True); bad += not ok
print("RESULT:", "FAIL" if bad else "PASS"); sys.exit(bad != 0)
