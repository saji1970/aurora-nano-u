"""Shows on the netlist of the whole eye chip that raw pixels cannot reach a pin. The method is that of ../../eye/formal/cone.py:
walk back from every output pin through all logic, flip-flops and memories; every cell counts as mixing all its
inputs, and the AI engine is a closed box that may do anything. The walk stops at three places only:
  map_next   300 bits per released map
  g_pixel    the pixels that leave g1e_gate; what passes there is proved in gate.sv
  set_data   the camera's settings on their way out of the memory, before the first picture; that the way is shut
             afterwards, and stays shut, is proved in shut.sv
Then versions with a deliberate leak, which the walk has to find."""
import json, pathlib, subprocess, sys, tempfile, concurrent.futures
HERE = pathlib.Path(__file__).resolve().parent; RTL = HERE.parent / "rtl"; EYE = HERE.parents[1] / "eye"; sys.path.insert(0, str(EYE / "formal"))
FILES = [EYE / "rtl" / f for f in ("g1n_sha256.sv", "g1n_gate.sv", "g1n_eye.sv")] + sorted(RTL.glob("*.sv"))
BOX = (EYE / "formal" / "npu_box.v").read_text() + "\n(* blackbox *) module g1e_fuses (output [255:0] hash); endmodule\n"

def netlist(change=()):
    (HERE.parent / "build").mkdir(exist_ok=True); d = pathlib.Path(tempfile.mkdtemp(prefix="cone-", dir=HERE.parent / "build")); (d / "box.v").write_text(BOX)
    for f in FILES:
        t = f.read_text()
        for name, a, b in change:
            if name == f.name: assert t.count(a) == 1, a; t = t.replace(a, b)
        (d / f.name).write_text(t)
    r = subprocess.run(["yowasp-yosys", "-q", "-p", f"read_slang --threads 1 --top g1e_chip --blackboxed-module g1_npu2 --blackboxed-module g1e_fuses box.v {' '.join(f.name for f in FILES)}; setattr -mod -unset keep_hierarchy; flatten; proc; opt_clean; write_json chip.json"], cwd=d, capture_output=True, text=True)
    if r.returncode: sys.exit(r.stdout + r.stderr)
    return json.loads((d / "chip.json").read_text())["modules"]["g1e_chip"]

def where(memid): return "the memory" if "u_mem" in memid else "the camera's ring" if "u_ring" in memid else "the line of pixels" if "u_row" in memid else None
def walk(m, cuts):
    driver, mem = {}, {}
    for name, c in m["cells"].items():
        for p, bits in c["connections"].items():
            if c["port_directions"][p] == "output":
                for b in bits: driver[b] = name
        if c["type"].startswith(("$memwr", "$meminit")): mem.setdefault(c["parameters"]["MEMID"], []).append(name)
    raw = set(m["ports"]["cam_d"]["bits"]); stop = set()
    for n in cuts: stop |= set(m["netnames"]["u_core." + n]["bits"])
    res = {}
    for o, v in m["ports"].items():
        if v["direction"] != "output": continue
        todo, seen, cells, hit = [b for b in v["bits"] if isinstance(b, int)], set(), set(), set()
        while todo:
            b = todo.pop()
            if b in seen or b in stop: continue
            seen.add(b)
            if b in raw: hit.add("the camera's pixels"); continue
            c = driver.get(b)
            if c is None or c in cells: continue
            cells.add(c); cell = m["cells"][c]; group = [c]; k = cell["parameters"].get("MEMID", "")
            if cell["type"] == "g1_npu2": hit.add("the AI engine"); continue
            if cell["type"] in ("$mem", "$mem_v2") or cell["type"].startswith("$memrd"):
                if where(k): hit.add(where(k)); continue
                group += mem.get(k, [])
            for g in group:
                g = m["cells"][g]
                for p, v2 in g["connections"].items():
                    if g["port_directions"][p] == "input": todo += [x for x in v2 if isinstance(x, int)]
        res[o] = (hit, len(cells))
    return res

CUTS = ("map_next", "g_pixel", "set_data"); C = "g1e_core.sv"
LEAKS = [
    ("the processor can read the ring", (C, "rdata <= 32'h4559_4532;", "rdata <= ring_q[31:0];")),
    ("the processor sees when the engine is ready", (C, "rdata <= {29'd0, bare", "rdata <= {28'd0, e_irq, bare")),
    ("the processor sees that a row came too late", (C, "rdata <= count;", "rdata <= {overrun, count[30:0]};")),
    ("the map comes when the engine is ready", (C, "if (release_m) begin map", "if (release_m || e_irq) begin map")),
    ("people uncovered depends on the engine", (C, ".allow(bare && allow_key)", ".allow(bare && (allow_key || e_irq))")),
    ("pixels around the gate", (C, "o_d <= g_pixel;", "o_d <= px;")),
    ("the photo's hash sees what is under the grey", (C, "ff[fw[2:0]] <= {g_pixel, gs};", "ff[fw[2:0]] <= {px, gs};")),
    ("a pixel bends the lamp", (C, ".recording(g_lamp)", ".recording(g_lamp ^ px[0])")),
    ("the settings' way stays open", (C, "assign set_data = ready ? 64'd0 : mem_q;", "assign set_data = 64'd0; wire [63:0] set_open = mem_q;"), (C, ".data(set_data)", ".data(set_open)")),
    ("a pixel on the camera's clock", ("g1e_chip.sv", "cam_mclk <= rst_n && !cam_mclk;", "cam_mclk <= rst_n && !cam_mclk ^ cam_d[0];"))]
def main():
    bad = False
    with concurrent.futures.ThreadPoolExecutor(4) as e:
        nets = [e.submit(netlist)] + [e.submit(netlist, ch) for _, *ch in LEAKS]; m = nets[0].result()
        assert "g1_npu2" in {c["type"] for c in m["cells"].values()}
        r = walk(m, CUTS); print("the eye chip, every output pin")
        for o, (hit, n) in r.items(): bad |= bool(hit); print(f"  {o:12s} {n:5d} cells behind it, " + ("RAW: " + ", ".join(sorted(hit)) if hit else "no raw data"))
        for c in CUTS:
            r = walk(m, [x for x in CUTS if x != c]); at = [o for o, (h, _) in r.items() if h]; bad |= not at
            print(f"{c} opened: raw data {'arrives, as it must, at ' + ', '.join(at) if at else 'NOT FOUND'}")
        for (title, *_), n in zip(LEAKS, nets[1:]):
            at = [o for o, (h, _) in walk(n.result(), CUTS).items() if h]; bad |= not at
            print(f"deliberate leak, {title}: {'found at ' + ', '.join(at) if at else 'NOT FOUND'}")
    sys.exit("FAIL" if bad else print("PASS"))
if __name__ == "__main__": main()
