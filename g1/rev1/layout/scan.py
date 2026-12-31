#!/usr/bin/env python3
"""scan.py NETLIST LIB OUT.tcl MEMORIES.txt [PLACES]: plans the test wiring of the finished chip.
Reads the netlist after synthesis (netlist.tcl) and writes the changes as Tcl for scan.tcl:

  * Every flip-flop of the main clock that the tester can keep out of reset becomes a scan
    flip-flop in one of eight chains. Left out: the power-on reset, the test port itself, the
    flip-flops that use the falling edge or another clock (JTAG, the RAM's strobe).
  * All clock switches get their test input, so that shifting reaches every flip-flop.
  * The memory self test's wires between its controller and the SRAM blocks.

With PLACES (from layout/places.tcl on a placed design) the chains follow the positions."""
import collections, re, sys
netlist, lib, out, memories = sys.argv[1:5]
CHAINS = 8
def plain(n): return n.replace("\\", "")

func, cell, pin, block = collections.defaultdict(dict), None, None, None
for line in open(lib):
    m = re.match(r"\s*(cell|pin|ff|latch)\s*\(\"?([\w,]+)\"?\)", line)
    if m and m[1] == "cell": cell, block = m[2], None
    elif m: pin, block = m[2], m[1]
    elif (m := re.match(r'\s*function\s*:\s*"(.*)"', line)) and block == "pin": func[cell][pin] = m[1]

insts, driver = {}, {}
for line in open(netlist):
    name, master, *pins = line.rstrip("\n").split("\t")
    if name.startswith("port "): continue
    p = {x[1:].rsplit("=", 1)[0]: x.rsplit("=", 1)[1] for x in pins}
    insts[name] = (master, p)
    for x in pins:
        if x[0] == ">": driver[x.rsplit("=", 1)[1]] = (name, x[1:].rsplit("=", 1)[0])
test_cells = [n for n in insts if "g_test_" in n]
find = lambda text: [n for n in test_cells if re.search(text, plain(n))]
one = lambda text: (lambda f: f[0] if len(f) == 1 else sys.exit(f"scan.py: {text}: {len(f)} cells"))(find(text))

# Three-valued logic in scan mode with RST_N high: which reset pins are surely off?
known, codes = {}, {}
def value(net, depth=0):
    if net in known: return known[net]
    known[net] = None                                        # loops: unknown
    if net not in driver: return None
    name, pin = driver[net]; master, p = insts[name]
    v = None
    if master.startswith("sg13g2_tie"): v = "hi" in master
    elif plain(name).endswith("pad_RST_N"): v = True
    elif re.search(r"u_test[./]ctl\[2\]", plain(name)): v = True if pin == "Q" else None
    elif pin in func[master] and func[master][pin] not in ("IQ", "IQN") and "lgcp" not in master:
        f = func[master][pin]; names = sorted(set(re.findall(r"[A-Za-z_]\w*", f)))
        ins = [value(p[n]) for n in names]; results = set(); free = [i for i, x in enumerate(ins) if x is None]
        if f not in codes: codes[f] = compile(f.replace("!", "~").replace("*", "&").replace("+", "|"), "f", "eval")
        code = codes[f]
        for k in range(1 << len(free)):
            env = dict(zip(names, ins))
            for j, i in enumerate(free): env[names[i]] = k >> j & 1
            results.add(bool(eval(code, {}, env) & 1))
        v = results.pop() if len(results) == 1 else None
    known[net] = v
    return v
sys.setrecursionlimit(100000)
def clock(net):
    """(name of the source, inverted) behind buffers and clock switches"""
    flip = False
    while net in driver:
        name, _ = driver[net]; master, p = insts[name]
        if re.match(r"sg13g2_(buf|inv)_", master): flip ^= "_inv_" in master; net = p["A"]
        elif "lgcp" in master: net = p["CLK"]
        else: return plain(name), flip
    return "?", flip

chain, left = [], collections.Counter()
for n, (m, p) in insts.items():
    if not re.match(r"sg13g2_dfrbpq_\d$", m): continue
    q = plain(n)
    if re.search(r"(^|[./])(u_reset|u_test)[./]", q) and "u_mt" not in q: left["reset and test port"] += 1
    elif clock(p["CLK"]) != ("pad_CLK48", False): left["other clock or edge"] += 1
    elif value(p["RESET_B"]) is not True: left["reset not under control"] += 1
    else: chain.append(n)
natural = lambda s: [int(x) if x.isdigit() else x for x in re.split(r"(\d+)", plain(s))]
if len(sys.argv) > 5:
    at = {f[0]: (int(f[1]) / 1000, int(f[2]) / 1000) for f in (l.rstrip("\n").split("\t") for l in open(sys.argv[5])) if len(f) == 6}
    # flip-flops that are newer than the placement sit where their neighbour by name does
    last = (0.0, 0.0); missing = 0
    for n in sorted(chain, key=natural):
        if n in at: last = at[n]
        else: at[n] = last; missing += 1
    if missing > len(chain) // 50: sys.exit(f"scan.py: {missing} flip-flops have no place: is this the right placement?")
    # columns from left to right, up and down in turn, so that neighbours follow each other
    W = 100.0; chain.sort(key=lambda n: (int(at[n][0] // W), at[n][1] * (1 if int(at[n][0] // W) % 2 else -1)))
else: chain.sort(key=natural)

T = open(out, "w"); W = lambda s: T.write(s + "\n")
bus = lambda what, k: one(rf"(^|[./]){what}[./].*test_(in|out)\[{k}\]|(^|[./]){what}[./]g_test_(in|out)\[{k}\]")
W("# made by layout/scan.py")
W(f"set shift [out_net {{{bus('u_shift', 0)}}}]")
for n, (m, p) in insts.items():
    if "sg13g2_lgcp" in m: W(f"swap {{{n}}} sg13g2_slgcp_1; pin {{{n}}} SCE $shift")
size = -(-len(chain) // CHAINS)
for c in range(CHAINS):
    part = chain[c * size:(c + 1) * size]
    W(f"set net [out_net {{{bus('u_sin', c)}}}]")
    for n in part: W(f"set net [scan {{{n}}} {insts[n][0].replace('dfrbpq', 'sdfrbpq')} $net $shift]")
    W(f"pin {{{bus('u_sout', c)}}} A $net")
# memories
mems = sorted({re.match(r"(.*[./])?u_mt[./]", plain(n))[0] for n in insts if "u_mt" in n and "test_in" in n}, key=natural)
place = {}
for n in test_cells:
    if (m := re.match(r"((?:.*[./])?u_mt[./])u_(in|out)[./]g_test_\w+\[(\d+)\]", plain(n))): place[m[1], m[2], int(m[3])] = n
for k in range(16):
    W(f"set net [out_net {{{bus('u_bus', k)}}}]")
    for m in mems: W(f"pin {{{place[m, 'in', k]}}} A $net")
for i, m in enumerate(mems): W(f"pin {{{bus('u_res', i)}}} A [out_net {{{place[m, 'out', 0]}}}]")
if len(find(r"(^|[./])u_res[./]g_test_in")) != len(mems): sys.exit(f"scan.py: {len(mems)} memories, but {len(find('u_res[./]g_test_in'))} result bits")
T.close()
open(memories, "w").write("".join(f"{i} {m[:-6]}\n" for i, m in enumerate(mems)))
print(f"scan.py: {len(chain):,} flip-flops in {CHAINS} chains of {size:,} at most; left out: {dict(left)}; {len(mems)} memories")
