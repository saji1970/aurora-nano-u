"""Shows on the netlist of the eye that raw pixels cannot reach the rest of the chip.

From every output of the eye, walk back through all logic, flip-flops and memories to whatever can
influence it, now or any number of clocks later. Every cell counts as mixing all its inputs, so the walk
can only find too much, never too little. The AI engine is a closed box: all its outputs count as raw.

There are two gates, and the walk stops at them:  map_next (300 bits per released map) and the pixels
that leave g1n_gate. Everything else must never meet camera pixels, the engine, the eye's memory or
the camera ring. What passes g1n_gate is proved in gate.sv.

Then the same walk is made on versions with a deliberate leak, which it has to find."""
import json, pathlib, subprocess, sys, tempfile
HERE = pathlib.Path(__file__).resolve().parent; RTL = HERE.parent / "rtl"
FILES = ["g1n_sha256.sv", "g1n_gate.sv", "g1n_eye.sv"]

def netlist(change=()):
    d = pathlib.Path(tempfile.mkdtemp(dir=HERE.parent / "build")); (d / "npu_box.v").write_text((HERE / "npu_box.v").read_text())
    for f in FILES:
        t = (RTL / f).read_text()
        for name, a, b in change:
            if name == f: assert t.count(a) == 1, a; t = t.replace(a, b)
        (d / f).write_text(t)
    r = subprocess.run(["yowasp-yosys", "-q", "-p", f"read_slang --threads 1 --top g1n_eye --blackboxed-module g1_npu2 -G WORDS=90112 npu_box.v {' '.join(FILES)}; flatten; proc; opt_clean; write_json eye.json"], cwd=d, capture_output=True, text=True)
    if r.returncode: sys.exit(r.stdout + r.stderr)
    return json.loads((d / "eye.json").read_text())["modules"]["g1n_eye"]

def where(memid): return "eye memory" if "u_mem" in memid else "camera ring" if "u_ring" in memid else None

def walk(m, cuts):
    driver, sources = {}, {}
    for name, c in m["cells"].items():
        dirs = c["port_directions"]
        for p, bits in c["connections"].items():
            if dirs[p] == "output":
                for b in bits: driver[b] = name
    mem = {}                                                    # memory name -> cells that write it
    for name, c in m["cells"].items():
        if c["type"].startswith("$memwr") or c["type"].startswith("$meminit"): mem.setdefault(c["parameters"]["MEMID"], []).append(name)
    names = m["netnames"]
    def net(n): return set(names[n]["bits"])
    raw = {b: "camera pixels" for b in m["ports"]["cam_pixel"]["bits"]}
    stop = set().union(*(net(n) for n in cuts)) if cuts else set()
    outs = {p: v["bits"] for p, v in m["ports"].items() if v["direction"] == "output"}; res = {}
    for o, bits in outs.items():
        todo, seen, cells, hit = [b for b in bits if isinstance(b, int)], set(), set(), set()
        while todo:
            b = todo.pop()
            if b in seen or b in stop: continue
            seen.add(b)
            if b in raw: hit.add(raw[b]); continue
            c = driver.get(b)
            if c is None or c in cells: continue
            cells.add(c); cell = m["cells"][c]; group = [c]
            if cell["type"] == "g1_npu2": hit.add("AI engine"); continue
            if cell["type"].startswith("$memrd"): 
                k = cell["parameters"]["MEMID"]; group += mem.get(k, [])
                w = where(k)
                if w: hit.add(w); continue
            elif cell["type"] in ("$mem_v2", "$mem"):
                w = where(cell["parameters"]["MEMID"])
                if w: hit.add(w); continue
            for g in group:
                for p, v in m["cells"][g]["connections"].items():
                    if m["cells"][g]["port_directions"][p] == "input": todo += [x for x in v if isinstance(x, int)]
        res[o] = (hit, len(cells))
    return res

CUTS = ("map_next", "g_pixel")
def show(title, r):
    print(title)
    for o, (hit, n) in r.items(): print(f"  {o:8s} {n:5d} cells behind it, " + ("no raw data" if not hit else "RAW: " + ", ".join(sorted(hit))))
    return any(h for h, _ in r.values())

def main():
    (HERE.parent / "build").mkdir(exist_ok=True); m = netlist(); bad = False
    kinds = {c["type"] for c in m["cells"].values()}; assert "g1_npu2" in kinds
    bad |= show("the eye, gates closed", walk(m, CUTS))
    # each gate really carries something, otherwise the test would say nothing
    for c in CUTS:
        r = walk(m, [x for x in CUTS if x != c]); found = any(h for h, _ in r.values()); bad |= not found
        print(f"gate {c} opened: raw data {'arrives, as it must' if found else 'NOT FOUND'} at {', '.join(o for o, (h, _) in r.items() if h)}")
    E = "g1n_eye.sv"
    for title, *ch in [
        ("software can read the camera ring", (E, "6'd7:    rdata <= 32'h4559_4531;", "6'd7:    rdata <= ring_q[31:0];")),
        ("software sees when the engine is ready", (E, "6'd0:    rdata <= {16'd0,", "6'd0:    rdata <= {15'd0, e_irq,")),
        ("software sees that a row came too late", (E, "6'd6:    rdata <= count;", "6'd6:    rdata <= {overrun, count[30:0]};")),
        ("the map comes when the engine is ready", (E, "if (release_m && see) begin map", "if ((release_m || e_irq) && see) begin map")),
        ("people uncovered depends on what the engine says", (E, ".allow(bare && allow_key)", ".allow(bare && (allow_key || e_irq))")),
        ("photo words around the gate", (E, "ff[fw[4:0]] <= {g_pixel, gs};", "ff[fw[4:0]] <= {cam_pixel, gs};"))]:
        r = walk(netlist(ch), CUTS); found = any(h for h, _ in r.values()); bad |= not found
        print(f"deliberate leak, {title}: {'found' if found else 'NOT FOUND'} at {', '.join(o for o, (h, _) in r.items() if h)}")
    sys.exit("FAIL" if bad else print("PASS"))
if __name__ == "__main__": main()
