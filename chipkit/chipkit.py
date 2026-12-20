#!/usr/bin/env python3
"""ChipKit: from one chip.yaml to a tape-out package, with open-source tools.

    chipkit new  <dir>                 start a chip from the template
    chipkit run  <chip.yaml> [stages]  run stages (default: all of them, in order)
    chipkit plan <chip.yaml>           show pads, die and core size, without running
    chipkit report <chip.yaml>         rebuild the dashboard (build/report/index.html)

Stages, in order:
    check     spec, pad ring fit, RTL lint
    sim       tests (cocotb with a Python reference model, or any command)
    generate  chip top with pads, ORFS config, timing constraints, power grid, seal ring
    synth     Yosys synthesis; stops early if the logic does not fit the core
    layout    floorplan, placement, clock tree, routing (OpenROAD)
    fill      IHP filler + tight metal and GatPoly fill (density rules)
    sta       sign-off timing, 3 corners, routed parasitics
    lvs       layout vs schematic (IHP deck, pad cells as black boxes)
    drc       density check first (minutes), then full IHP DRC
    package   IHP Open-Silicon repository layout: GDS, netlists, info.json, docs

Tools come from the ChipKit Docker image (chipkit/docker). Run on a machine with
Docker and ChipKit starts the image itself; inside the image it runs directly.
"""
import argparse
import datetime as dt
import glob
import gzip
import html
import json
import math
import os
import re
import shutil
import subprocess
import sys
import time

import yaml

HERE = os.path.dirname(os.path.abspath(__file__))
FLOW = os.path.join(HERE, "flow")
STAGES = ["check", "sim", "generate", "synth", "layout", "fill", "sta", "lvs", "drc", "package"]
IMAGE = os.environ.get("CHIPKIT_IMAGE", "chipkit:dev")

# ---------------------------------------------------------------- IHP SG13G2 facts
SITE_W, SITE_H = 0.48, 3.78          # standard cell site
PAD_W = 80.0                         # sg13g2_IOPad* width along the die edge
CORNER = 180.0                       # corner cell / pad cell height
CORE_MARGIN = 351.0                  # pad ring + bond pads + power ring, from the die edge
PAD_ROW_INSET = 320.5                # seal-ring offset + bond pad + pad height: pad rows start here
PAD_CELL = {"in": "sg13g2_IOPadIn", "out": "sg13g2_IOPadOut4mA", "inout": "sg13g2_IOPadInOut4mA"}
DRIVE = {4: "4mA", 16: "16mA", 30: "30mA"}
POWER = [("sg13g2_IOPadVdd", "sg13g2_IOPadVss"), ("sg13g2_IOPadIOVdd", "sg13g2_IOPadIOVss")]
SIDES = ["north", "east", "south", "west"]


class SpecError(Exception):
    pass


def snap_down(v, g):
    return round(math.floor(v / g + 1e-6) * g, 3)


def snap_up(v, g):
    return round(math.ceil(v / g - 1e-6) * g, 3)


# ---------------------------------------------------------------- spec
class Chip:
    def __init__(self, path):
        self.yaml_path = os.path.abspath(path)
        self.dir = os.path.dirname(self.yaml_path)
        with open(path) as f:
            s = yaml.safe_load(f) or {}
        self.s = s
        need = ["name", "top", "rtl", "pins", "clock"]
        missing = [k for k in need if k not in s]
        if missing:
            raise SpecError(f"chip.yaml is missing: {', '.join(missing)}")
        self.name = s["name"]
        if not re.fullmatch(r"[a-z][a-z0-9_]*", self.name):
            raise SpecError("name must be lower case letters, digits and _ (it names files and the top cell)")
        self.top = s["top"]
        self.process = s.get("process", "ihp-sg13g2")
        if self.process != "ihp-sg13g2":
            raise SpecError("only process: ihp-sg13g2 is supported so far")
        self.die_mm = s.get("die_mm", "auto")
        if isinstance(self.die_mm, (int, float)):
            self.die_mm = [self.die_mm, self.die_mm]
        self.rtl = [self.abs(p) for p in s["rtl"]]
        self.clock = s["clock"]
        if "port" not in self.clock or "mhz" not in self.clock:
            raise SpecError("clock needs port and mhz, e.g. clock: {port: clk, mhz: 50}")
        self.period = round(1000.0 / float(self.clock["mhz"]), 3)
        self.flow = s.get("flow", {})
        self.tests = s.get("tests", [])
        self.ihp = s.get("ihp", {})
        self.build = os.path.join(self.dir, s.get("build_dir", "build"))
        self.pins = self._pins(s["pins"])
        if self.die_mm == "auto":
            # smallest die, in 0.25 mm steps from 1.0 mm, whose pad ring holds every pin
            self.die_mm = [1.0, 1.0]
            while True:
                self._geometry()
                try:
                    self._pads()
                    break
                except SpecError:
                    if self.die_mm[0] >= 5.0:
                        raise
                    self.die_mm = [self.die_mm[0] + 0.25] * 2
            self.die_auto = True
        else:
            self.die_auto = False
            self._geometry()
            self._pads()

    def abs(self, p):
        return os.path.normpath(os.path.join(self.dir, p))

    def _pins(self, pins):
        out = []
        for name, p in pins.items():
            p = p or {}
            d = p.get("dir", "in")
            if d not in PAD_CELL:
                raise SpecError(f"pin {name}: dir must be in, out or inout")
            w = int(p.get("width", 1))
            bits = [name] if w == 1 else [f"{name}_{i}" for i in range(w)]
            for i, b in enumerate(bits):
                out.append({"port": name, "bit": None if w == 1 else i, "pad": b, "dir": d,
                            "async": bool(p.get("async", False)), "side": p.get("side"),
                            "drive": int(p.get("drive_ma", 4))})
        ports = {p["port"] for p in out}
        if self.clock["port"] not in ports:
            raise SpecError(f"clock port {self.clock['port']} is not in pins")
        return out

    def _geometry(self):
        w, h = (float(x) * 1000.0 for x in self.die_mm)
        self.die = (snap_down(w, SITE_W), snap_down(h, SITE_H))
        self.core = (snap_up(CORE_MARGIN, SITE_W), snap_up(CORE_MARGIN, SITE_H),
                     snap_down(self.die[0] - CORE_MARGIN, SITE_W), snap_down(self.die[1] - CORE_MARGIN, SITE_H))
        if self.core[2] - self.core[0] < 100 or self.core[3] - self.core[1] < 100:
            raise SpecError(f"die {self.die_mm} mm leaves no room for a core inside the pad ring; use at least 1.0 mm")
        self.core_area_mm2 = (self.core[2] - self.core[0]) * (self.core[3] - self.core[1]) / 1e6
        # IHP's seal ring sits just inside the die, on a 0.1 um size
        self.sealring = tuple(math.floor((d - 0.01) * 10) / 10 for d in self.die)

    def _pads(self):
        """Spread signal pads over the four sides; each side gets one supply pair in
        the middle (north/south: core 1.2 V, east/west: I/O 3.3 V)."""
        sides = {s: [] for s in SIDES}
        free = []
        for p in self.pins:
            if p["side"]:
                if p["side"] not in sides:
                    raise SpecError(f"pin {p['pad']}: side must be one of {SIDES}")
                sides[p["side"]].append(p)
            else:
                free.append(p)
        # pins without a side go round the die in chip.yaml order, an even share per side,
        # so a bus stays together
        total = len(self.pins)
        share = [total // 4 + (1 if i < total % 4 else 0) for i in range(4)]
        k = 0
        for i, s in enumerate(SIDES):
            while len(sides[s]) < share[i] and k < len(free):
                sides[s].append(free[k])
                k += 1
        for p in free[k:]:
            s = min(SIDES, key=lambda x: (len(sides[x]), SIDES.index(x)))
            sides[s].append(p)
        self.side_pads = {}
        counter = {}
        for i, s in enumerate(SIDES):
            sig = [f"sg13g2_IOPad_{p['pad']}" for p in sides[s]]
            vdd, vss = POWER[i % 2]
            n = counter.get(vdd, 0)
            counter[vdd] = n + 1
            pwr = [f"{vdd}_{n}", f"{vss}_{n}"]
            half = (len(sig) + 1) // 2
            self.side_pads[s] = sig[:half] + pwr + sig[half:]
        self.sides = sides
        for s, names in self.side_pads.items():
            room = (self.die[0] if s in ("north", "south") else self.die[1]) - 2 * PAD_ROW_INSET
            if len(names) * PAD_W > room:
                raise SpecError(f"{len(names)} pads do not fit on the {s} side of a {self.die_mm} mm die "
                                f"(room for {max(0, int(room // PAD_W))}); make the die larger, move pins, "
                                f"or set die_mm: auto")

    def power_pads(self):
        out = []
        for names in self.side_pads.values():
            out += [n for n in names if not n.startswith("sg13g2_IOPad_")]
        return out


# ---------------------------------------------------------------- status + report
class Status:
    def __init__(self, chip):
        self.chip = chip
        self.path = os.path.join(chip.build, "status.json")
        os.makedirs(chip.build, exist_ok=True)
        try:
            self.d = json.load(open(self.path))
        except (OSError, ValueError):
            self.d = {}
        self.d.setdefault("stages", {})
        self.d["chip"] = chip.name

    def set(self, stage, state, **kw):
        st = self.d["stages"].setdefault(stage, {})
        st["state"] = state
        now = dt.datetime.now(dt.timezone.utc).isoformat(timespec="seconds")
        if state == "running":
            st.clear()
            st.update(state=state, started=now)
        else:
            st["ended"] = now
        st.update(kw)
        self.save()

    def save(self):
        json.dump(self.d, open(self.path, "w"), indent=2)
        write_report(self.chip, self.d)


def write_report(chip, d):
    rdir = os.path.join(chip.build, "report")
    os.makedirs(rdir, exist_ok=True)
    icon = {"pass": "&#10004;", "fail": "&#10008;", "running": "&#9203;", "warn": "&#9888;"}
    rows = []
    for s in STAGES:
        st = d["stages"].get(s, {})
        state = st.get("state", "waiting")
        dur = ""
        if st.get("started") and st.get("ended"):
            t = (dt.datetime.fromisoformat(st["ended"]) - dt.datetime.fromisoformat(st["started"])).total_seconds()
            dur = f"{int(t // 60)} min {int(t % 60)} s" if t >= 60 else f"{int(t)} s"
        log = st.get("log")
        loglink = f'<a href="../{html.escape(os.path.relpath(log, chip.build))}">log</a>' if log else ""
        rows.append(f'<tr class="{state}"><td>{icon.get(state, "&#9675;")}</td><td>{s}</td>'
                    f'<td class="wrap">{html.escape(st.get("summary", state))}</td><td>{dur}</td><td>{loglink}</td></tr>')
    metrics = d.get("metrics", {})
    mrows = "".join(f"<tr><td>{html.escape(k)}</td><td>{html.escape(str(v))}</td></tr>" for k, v in metrics.items())
    img = '<img src="layout.png" alt="layout">' if os.path.exists(os.path.join(rdir, "layout.png")) else \
        '<p class="muted">The layout picture appears after the layout stage.</p>'
    running = any(st.get("state") == "running" for st in d["stages"].values())
    refresh = '<meta http-equiv="refresh" content="15">' if running else ""
    pads = "".join(f"<tr><td>{s}</td><td>{', '.join(n.replace('sg13g2_IOPad_', '').replace('sg13g2_IOPad', '') for n in chip.side_pads[s])}</td></tr>" for s in SIDES)
    page = f"""<!DOCTYPE html><html><head><meta charset="utf-8">{refresh}
<title>{chip.name}: ChipKit</title><style>
body{{font:15px/1.45 system-ui,sans-serif;margin:2rem auto;max-width:1100px;padding:0 1rem;color:#1d232b}}
h1{{font-size:1.5rem;margin:0}} .muted{{color:#69707a}} table{{border-collapse:collapse;width:100%}}
td{{padding:.35rem .6rem;white-space:nowrap;border-bottom:1px solid #e4e7eb;vertical-align:top}} .grid{{display:grid;grid-template-columns:1fr 1fr;gap:2rem}}
tr.pass td:first-child{{color:#1a7f37}} tr.fail td:first-child{{color:#cf222e}} tr.running td:first-child{{color:#9a6700}}
tr.fail{{background:#fff1f0}} tr.running{{background:#fff8e1}} img{{width:100%;border:1px solid #e4e7eb;border-radius:6px;background:#000}}
h2{{font-size:1.05rem;margin:1.6rem 0 .5rem}} td.wrap{{white-space:normal}}
</style></head><body>
<h1>{chip.name}</h1><p class="muted">{chip.process} &middot; die {chip.die[0]:.0f} &times; {chip.die[1]:.0f} &micro;m &middot;
core {chip.core_area_mm2:.2f} mm&sup2; &middot; {chip.clock['mhz']} MHz &middot; updated {html.escape(dt.datetime.now(dt.timezone.utc).strftime('%Y-%m-%d %H:%M UTC'))}</p>
<div class="grid"><div><h2>Steps</h2><table>{''.join(rows)}</table>
<h2>Results</h2><table>{mrows or '<tr><td class="muted">none yet</td></tr>'}</table>
<h2>Pad ring</h2><table>{pads}</table></div>
<div><h2>Layout</h2>{img}</div></div></body></html>"""
    with open(os.path.join(rdir, "index.html"), "w") as f:
        f.write(page)


# ---------------------------------------------------------------- helpers
def sh(cmd, log, cwd=None, env=None, check=True):
    """Run a shell command, output to a log file; raise with the log tail on failure."""
    os.makedirs(os.path.dirname(log), exist_ok=True)
    e = dict(os.environ)
    e.update(env or {})
    with open(log, "a") as f:
        f.write(f"\n$ {cmd}\n")
        f.flush()
        r = subprocess.run(cmd, shell=True, cwd=cwd, env=e, stdout=f, stderr=subprocess.STDOUT, executable="/bin/bash")
    if check and r.returncode:
        tail = "".join(open(log, errors="replace").readlines()[-25:])
        raise StageFail(f"command failed ({r.returncode}): {cmd.split()[0]} ...", tail)
    return r.returncode


class StageFail(Exception):
    def __init__(self, summary, detail=""):
        super().__init__(summary)
        self.summary, self.detail = summary, detail


def pdk():
    p = os.environ.get("PDK_ROOT", "/opt/IHP-Open-PDK")
    return os.path.join(p, "ihp-sg13g2")


def orfs_dirs(chip):
    w = os.path.join(chip.build, "orfs")
    tag = os.path.join("ihp-sg13g2", chip.name, "base")
    return {k: os.path.join(w, k, tag) for k in ("results", "reports", "logs")} | {"work": w}


def metric(d, k, v):
    d.setdefault("metrics", {})[k] = v


# ---------------------------------------------------------------- stages
def st_check(chip, st, log):
    for f in chip.rtl:
        if not os.path.exists(f):
            raise StageFail(f"RTL file not found: {f}")
    gen_wrapper(chip, os.path.join(chip.build, "lint_chip.v"))
    io = os.path.join(pdk(), "libs.ref/sg13g2_io/verilog/sg13g2_io.v")
    srcs = " ".join(chip.rtl)
    sh(f"iverilog -g2012 -Wall -t null -s {chip.top} {srcs}", log)
    sh(f"iverilog -g2012 -t null -s {chip.name}_chip {srcs} {chip.build}/lint_chip.v {io}", log)
    warn = [l for l in open(log) if "warning" in l.lower() and "timescale" not in l.lower()]
    n = sum(len(v) for v in chip.side_pads.values())
    return f"spec ok, {len(chip.pins)} signal + {len(chip.power_pads())} power pads ({n} total), lint {len(warn)} warnings"


def st_sim(chip, st, log):
    if not chip.tests:
        return "warn", "no tests in chip.yaml: add a cocotb test with a reference model"
    passed = failed = 0
    for i, t in enumerate(chip.tests):
        kind = t.get("kind", "cocotb")
        if kind == "command":
            rc = sh(t["run"], log, cwd=chip.dir, check=False)
            passed, failed = passed + (rc == 0), failed + (rc != 0)
            continue
        from cocotb_tools.runner import get_runner
        tdir = chip.abs(t.get("dir", "tests"))
        bdir = os.path.join(chip.build, "sim", f"t{i}")
        r = get_runner("icarus")
        with open(log, "a") as f:
            sys.stdout.flush()
            old = os.dup(1), os.dup(2)
            os.dup2(f.fileno(), 1)
            os.dup2(f.fileno(), 2)
            try:
                r.build(sources=chip.rtl, hdl_toplevel=t.get("top", chip.top), build_dir=bdir,
                        timescale=("1ns", "1ps"), always=True)
                xml = r.test(hdl_toplevel=t.get("top", chip.top), test_module=t["module"], test_dir=tdir,
                             build_dir=bdir, results_xml=os.path.join(bdir, "results.xml"),
                             extra_env={str(k): str(v) for k, v in t.get("env", {}).items()})
            finally:
                sys.stdout.flush()
                os.dup2(old[0], 1)
                os.dup2(old[1], 2)
        body = open(xml).read()
        n = len(re.findall(r"<testcase ", body))
        bad = len(re.findall(r"<failure", body)) + len(re.findall(r"<error", body))
        passed, failed = passed + n - bad, failed + bad
    metric(st.d, "tests passed", f"{passed} of {passed + failed}")
    if failed:
        raise StageFail(f"{failed} of {passed + failed} tests failed")
    return f"{passed} tests passed"


def gen_wrapper(chip, path):
    ports = []
    for p in chip.pins:
        if p["port"] not in ports:
            ports.append(p["port"])
    widths = {}
    for p in chip.pins:
        widths[p["port"]] = widths.get(p["port"], 0) + 1
    L = [f"// {chip.name}_chip: {chip.top} inside the IHP SG13G2 pad ring. Generated by ChipKit from chip.yaml.",
         "`default_nettype none", "", f"module {chip.name}_chip ("]
    L.append(",\n".join(f"    inout wire {p['pad']}_PAD" for p in chip.pins))
    L.append(");")
    for port in ports:
        w = widths[port]
        L.append(f"    wire {'[' + str(w - 1) + ':0] ' if w > 1 else ''}{port};")
    for p in chip.pins:
        sig = p["port"] if p["bit"] is None else f"{p['port']}[{p['bit']}]"
        inst = f"sg13g2_IOPad_{p['pad']}"
        if p["dir"] == "in":
            L.append(f"    sg13g2_IOPadIn {inst} (.pad({p['pad']}_PAD), .p2c({sig}));")
        elif p["dir"] == "out":
            cell = "sg13g2_IOPadOut" + DRIVE.get(p["drive"], "4mA")
            L.append(f"    {cell} {inst} (.pad({p['pad']}_PAD), .c2p({sig}));")
        else:
            raise SpecError("inout pins need oe/in/out core ports: not supported yet, use separate in and out pins")
    for n in chip.power_pads():
        L.append(f"    (* keep *) {n.rsplit('_', 1)[0]} {n} ();")
    conns = ", ".join(f".{port}({port})" for port in ports)
    L += [f"    {chip.top} u_core ({conns});", "endmodule", "", "`default_nettype wire", ""]
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").write("\n".join(L))


def gen_sdc(chip, path):
    clk = chip.clock["port"]
    io_delay = round(chip.period * 0.25, 3)
    async_in = [f"{p['pad']}_PAD" for p in chip.pins if p["dir"] == "in" and p["async"] and p["port"] != clk]
    sync_in = [f"{p['pad']}_PAD" for p in chip.pins if p["dir"] == "in" and not p["async"] and p["port"] != clk]
    outs = [f"{p['pad']}_PAD" for p in chip.pins if p["dir"] == "out"]
    L = [f"# {chip.name}: timing constraints, generated by ChipKit. {chip.clock['mhz']} MHz from the {clk} pad.",
         f"current_design {chip.name}_chip",
         "set_units -time ns -resistance kOhm -capacitance pF -voltage V -current uA",
         "set_max_fanout 8 [current_design]", "set_max_capacitance 0.5 [current_design]",
         "set_max_transition 3 [current_design]", f"set clk_period {chip.period}",
         f"set_ideal_network [get_pins sg13g2_IOPad_{clk}/p2c]",
         f"create_clock [get_pins sg13g2_IOPad_{clk}/p2c] -name clk_core -period $clk_period "
         "-waveform [list 0 [expr { $clk_period / 2.0 }]]",
         "create_clock -name vclk_core -period $clk_period",
         "set_clock_latency 0.480 [get_clocks clk_core]", "set_clock_latency 0.480 [get_clocks vclk_core]",
         "set_clock_uncertainty -setup 0.25 [get_clocks clk_core]",
         "set_clock_uncertainty -hold  0.10 [get_clocks clk_core]",
         "set_clock_transition 0.25 [get_clocks clk_core]",
         f"set_driving_cell -lib_cell sg13g2_IOPadIn -pin pad [get_ports {clk}_PAD]"]
    if async_in:
        L += ["# asynchronous inputs: synchronised inside the core, not timed",
              f"set async_inputs [get_ports {{{' '.join(async_in)}}}]",
              "set_driving_cell -lib_cell sg13g2_IOPadIn -pin pad $async_inputs",
              f"set_input_delay {io_delay} -clock vclk_core $async_inputs", "set_false_path -from $async_inputs"]
    if sync_in:
        L += [f"set sync_inputs [get_ports {{{' '.join(sync_in)}}}]",
              "set_driving_cell -lib_cell sg13g2_IOPadIn -pin pad $sync_inputs",
              f"set_input_delay {io_delay} -clock vclk_core $sync_inputs"]
    if outs:
        L += [f"set outputs [get_ports {{{' '.join(outs)}}}]",
              f"set_output_delay {io_delay} -clock vclk_core $outputs"]
    L += ["set_load -pin_load 5 [all_inputs]", "set_load -pin_load 5 [all_outputs]", ""]
    open(path, "w").write("\n".join(L))


def gen_config(chip, ddir):
    f = chip.flow
    rtl = " \\\n    ".join([os.path.join(ddir, "rtl", os.path.basename(r)) for r in chip.rtl]
                         + [os.path.join(ddir, "rtl", f"{chip.name}_chip.v")])
    io = {s: " ".join(chip.side_pads[s]) for s in SIDES}
    c = chip.core
    L = f"""# {chip.name}: OpenROAD-flow-scripts configuration, generated by ChipKit from chip.yaml.
export DESIGN_NAME     = {chip.name}_chip
export DESIGN_NICKNAME = {chip.name}
export PLATFORM        = ihp-sg13g2
export VERILOG_FILES   = {rtl} \\
    $(PLATFORM_DIR)/verilog/sg13g2_io.v
export ADDITIONAL_LEFS += $(PLATFORM_DIR)/lef/sg13g2_io.lef $(PLATFORM_DIR)/lef/bondpad_70x70.lef
export ADDITIONAL_LIBS += $(PLATFORM_DIR)/lib/sg13g2_io_typ_1p2V_3p3V_25C.lib
export ADDITIONAL_SLOW_LIBS += $(PLATFORM_DIR)/lib/sg13g2_io_slow_1p08V_3p0V_125C.lib
export ADDITIONAL_FAST_LIBS += $(PLATFORM_DIR)/lib/sg13g2_io_fast_1p32V_3p6V_m40C.lib
export ADDITIONAL_GDS += $(PLATFORM_DIR)/gds/sg13g2_io.gds
export SDC_FILE = {ddir}/constraint.sdc
export DIE_AREA  = 0.0 0.0 {chip.die[0]} {chip.die[1]}
export CORE_AREA = {c[0]} {c[1]} {c[2]} {c[3]}
export MAX_ROUTING_LAYER = TopMetal2
export PLACE_DENSITY     = {f.get('place_density', 0.65)}
export TNS_END_PERCENT   = 100
export CORNERS           = slow fast
export USE_FILL          = 1
export IO_NORTH_PINS = {io['north']}
export IO_EAST_PINS  = {io['east']}
export IO_SOUTH_PINS = {io['south']}
export IO_WEST_PINS  = {io['west']}
export FOOTPRINT_TCL = $(PLATFORM_DIR)/pad.tcl
export GLOBAL_CONNECT_TCL = {ddir}/global_connect.tcl
export PDN_TCL            = {ddir}/pdn.tcl
export POST_PDN_TCL       = {ddir}/post_pdn.tcl
export SEAL_GDS = {ddir}/sealring.gds.gz
export SYNTH_MEMORY_MAX_BITS = {f.get('memory_max_bits', 16384)}
"""
    for k, v in f.get("orfs", {}).items():
        L += f"export {k} = {v}\n"
    open(os.path.join(ddir, "config.mk"), "w").write(L)


def st_generate(chip, st, log):
    ddir = os.path.join(chip.build, "design")
    shutil.rmtree(ddir, ignore_errors=True)
    os.makedirs(os.path.join(ddir, "rtl"))
    for r in chip.rtl:
        shutil.copy(r, os.path.join(ddir, "rtl"))
    gen_wrapper(chip, os.path.join(ddir, "rtl", f"{chip.name}_chip.v"))
    gen_sdc(chip, os.path.join(ddir, "constraint.sdc"))
    for f in ("pdn.tcl", "global_connect.tcl", "post_pdn.tcl"):
        shutil.copy(os.path.join(FLOW, "ihp-sg13g2", f), ddir)
    gen_config(chip, ddir)
    seal = os.path.join(ddir, "sealring.gds.gz")
    script = os.path.join(pdk(), "libs.tech/klayout/tech/scripts/sealring.py")
    sh(f"klayout -n sg13g2 -zz -r {script} -rd width={chip.sealring[1]} -rd length={chip.sealring[0]} "
       f"-rd output={seal}", log)
    pinout = ["| Side | Pads (in order) |", "| --- | --- |"]
    pinout += [f"| {s} | {', '.join(chip.side_pads[s])} |" for s in SIDES]
    open(os.path.join(ddir, "pinout.md"), "w").write("\n".join(pinout) + "\n")
    n = sum(len(v) for v in chip.side_pads.values())
    return f"chip top with {n} pads, SDC, power grid, seal ring {chip.sealring[0]} x {chip.sealring[1]} um"


def orfs_make(chip, target, log):
    d = orfs_dirs(chip)
    cfg = os.path.join(chip.build, "design", "config.mk")
    ncores = os.environ.get("CHIPKIT_CORES", str(os.cpu_count()))
    sh(f"cd $ORFS/flow && make DESIGN_CONFIG={cfg} WORK_HOME={d['work']} FLOW_VARIANT=base "
       f"NUM_CORES={ncores} {target}", log)


def st_synth(chip, st, log):
    orfs_make(chip, "synth", log)
    d = orfs_dirs(chip)
    stat = open(os.path.join(d["reports"], "synth_stat.txt")).read()
    m = re.findall(r"Chip area[^:]*:\s*([\d.]+)", stat) or re.findall(r"^\s*([\d.]+)\s+[\d.]+\s+cells\s*$", stat, re.M)
    cells = re.findall(r"^\s*(\d+)\s+\S+\s+\d+\s+\S+\s+cells\s*$", stat, re.M) or \
        re.findall(r"Number of cells:\s*(\d+)", stat)
    area = float(m[-1]) if m else 0.0
    pads = sum(len(v) for v in chip.side_pads.values())
    # pad cells are counted too; take them off (each sg13g2 pad is 80 x 180 um)
    logic = max(area - pads * PAD_W * CORNER, 0) / 1e6 if area > 1e5 else area / 1e6
    util = logic / chip.core_area_mm2
    metric(st.d, "logic area", f"{logic:.3f} mm² ({util * 100:.0f} % of core)")
    if cells:
        metric(st.d, "standard cells", str(int(cells[0]) - pads))
    # Aurora-Nano-U routes cleanly at 80 % here (ORFS synthesis area, before resizing);
    # above ~85 % placement runs out of room
    need = math.ceil((math.sqrt(logic / 0.7) + 2 * CORE_MARGIN / 1000) * 4) / 4
    if util > 0.85:
        raise StageFail(f"logic needs {util * 100:.0f} % of the core (max ~85 %): set die_mm: [{need}, {need}]")
    if util > 0.75:
        return "warn", f"{logic:.3f} mm², {util * 100:.0f} % of the core: tight; if routing fails, set die_mm: [{need}, {need}]"
    return f"{logic:.3f} mm², {util * 100:.0f} % of the core"


def st_layout(chip, st, log):
    orfs_make(chip, "", log)
    d = orfs_dirs(chip)
    gds = os.path.join(d["results"], "6_final.gds")
    if not os.path.exists(gds):
        raise StageFail("place and route finished without a GDS")
    rpt = os.path.join(d["reports"], "6_finish.rpt")
    txt = open(rpt).read() if os.path.exists(rpt) else ""
    ws = re.findall(r"^worst slack (?:max )?(-?[\d.]+)", txt, re.M)
    drt = glob.glob(os.path.join(d["logs"], "5_2_route.log"))
    viol = re.findall(r"Number of violations = (\d+)", open(drt[0]).read()) if drt else []
    if ws:
        metric(st.d, "routed slack (ORFS)", f"{ws[0]} ns")
    if viol:
        metric(st.d, "routing violations", viol[-1])
        if int(viol[-1]):
            raise StageFail(f"{viol[-1]} routing violations left: lower flow.place_density or make the die larger")
    render(chip, gds, log)
    return "routed, GDS written"


def render(chip, gds, log):
    out = os.path.join(chip.build, "report", "layout.png")
    lyp = os.path.join(pdk(), "libs.tech/klayout/tech/sg13g2.lyp")
    sh(f"klayout -zz -r {FLOW}/render_layout.py -rd gds={gds} -rd out={out} -rd lyp={lyp}", log, check=False)


def st_fill(chip, st, log):
    d = orfs_dirs(chip)
    sig = os.path.join(chip.build, "signoff")
    os.makedirs(sig, exist_ok=True)
    top = f"{chip.name}_chip"
    core = " ".join(str(x) for x in chip.core)
    f = os.path.join(FLOW, "ihp-sg13g2")
    shutil.copy(os.path.join(d["results"], "6_final.gds"), f"{sig}/{top}_nofill.gds")
    sh(f"klayout -b -r {f}/ihp_fill.drc -rd in_gds={sig}/{top}_nofill.gds -rd out_gds={sig}/{top}_ihpfill.gds "
       f"-rd top={top}", log)
    sh(f"klayout -b -r {f}/tight_metal_fill.drc -rd in_gds={sig}/{top}_ihpfill.gds -rd out_gds={sig}/{top}_mfill.gds "
       f"-rd top={top} -rd core='{core}'", log)
    sh(f"klayout -b -r {f}/tight_gatpoly_fill.drc -rd in_gds={sig}/{top}_mfill.gds -rd out_gds={sig}/{top}.gds "
       f"-rd top={top} -rd core='{core}'", log)
    render(chip, f"{sig}/{top}.gds", log)
    return "IHP filler, tight metal fill, GatPoly fill"


def st_sta(chip, st, log):
    d = orfs_dirs(chip)
    rpt = os.path.join(chip.build, "signoff", "sta_signoff.rpt")
    sh(f"RESULTS={d['results']} SDC={chip.build}/design/constraint.sdc openroad -no_init -exit "
       f"{FLOW}/ihp-sg13g2/sta_signoff.tcl > {rpt}", log)
    txt = open(rpt).read()
    setup = [float(x) for x in re.findall(r"worst setup slack \(ns\): (-?[\d.]+)", txt)]
    hold = [float(x) for x in re.findall(r"worst hold slack \(ns\):\s+(-?[\d.]+)", txt)]
    fmax = re.findall(r"fmax\s*=\s*([\d.]+)", txt)
    if not setup or not hold:
        raise StageFail("no timing results in sta_signoff.rpt", txt[-1500:])
    metric(st.d, "setup slack, worst corner", f"{min(setup):.2f} ns")
    metric(st.d, "hold slack, worst corner", f"{min(hold):.2f} ns")
    if fmax:
        metric(st.d, "fmax", f"{float(fmax[0]):.0f} MHz")
    if min(setup) < 0 or min(hold) < 0:
        raise StageFail(f"timing not met: setup {min(setup):.2f} ns, hold {min(hold):.2f} ns; lower clock.mhz")
    return f"met at {chip.clock['mhz']} MHz in 3 corners" + (f", fmax {float(fmax[0]):.0f} MHz" if fmax else "")


def st_lvs(chip, st, log):
    d = orfs_dirs(chip)
    sig = os.path.join(chip.build, "signoff")
    top = f"{chip.name}_chip"
    p, f = pdk(), os.path.join(FLOW, "ihp-sg13g2")
    shutil.copy(f"{f}/bondpad.cdl", sig)
    sh(f"RESULTS={d['results']} OUT={sig}/{top}.cdl BONDPAD={sig}/bondpad.cdl openroad -no_init -exit "
       f"{f}/write_cdl.tcl", log)
    cells = f"{p}/libs.ref/sg13g2_stdcell/cdl/sg13g2_stdcell.cdl {p}/libs.ref/sg13g2_io/cdl/sg13g2_io.cdl {sig}/bondpad.cdl"
    sh(f"cat {sig}/{top}.cdl {cells} > {sig}/{top}_lvs.cdl", log)
    lvs = f"{p}/libs.tech/klayout/tech/lvs"
    # pass 1: extract the layout with IHP's deck as shipped (its compare fails on the pad cells' own labels)
    sh(f"cd {lvs} && python3 run_lvs.py --layout={sig}/{top}.gds --netlist={sig}/{top}_lvs.cdl --topcell={top} "
       f"--run_dir={sig}/lvs --run_mode=deep", log, check=False)
    ext = f"{sig}/lvs/{top}_extracted.cir"
    if not os.path.exists(ext):
        raise StageFail("layout extraction failed")
    # pass 2: I/O cells as black boxes, the core and every pad connection compared device by device
    sh(f"python3 {f}/lvs_blackbox_pads.py {ext} {sig}/{top}.cdl {cells} > {sig}/{top}_lvs_bb.cdl", log)
    bb = os.path.join(os.path.dirname(lvs), "lvs_bb")
    if not os.access(os.path.dirname(lvs), os.W_OK):
        raise StageFail(f"{os.path.dirname(lvs)} must be writable for the black-box LVS deck")
    shutil.rmtree(bb, ignore_errors=True)
    shutil.copytree(lvs, bb)
    sh(f"cd {bb} && patch -s -p1 sg13g2.lvs < {f}/sg13g2_lvs_blackbox_pads.patch", log)
    start = os.path.getsize(log)
    sh(f"cd {bb} && python3 run_lvs.py --layout={sig}/{top}.gds --layout_netlist={ext} --netlist={sig}/{top}_lvs_bb.cdl "
       f"--topcell={top} --run_dir={sig}/lvs_bb --run_mode=deep", log, check=False)
    with open(log, errors="replace") as fh:
        fh.seek(start)
        txt = fh.read()
    if re.search(r"Congratulations! Netlists match", txt):
        metric(st.d, "LVS", "match")
        return "netlists match (pad cells as black boxes)"
    metric(st.d, "LVS", "mismatch")
    raise StageFail("netlists do not match: see signoff/lvs_bb/*.lvsdb in KLayout")


def drc_count(run_dir):
    n, rules = 0, {}
    for db in glob.glob(os.path.join(run_dir, "*.lyrdb")):
        txt = open(db, errors="replace").read()
        for cat in re.findall(r"<item>\s*(?:<tags\s*/>|<tags>.*?</tags>)?\s*<category>'?([^<']+)'?</category>", txt, re.S):
            rules[cat] = rules.get(cat, 0) + 1
            n += 1
    return n, rules


# IHP marks recommended (not required) rules with an R after the rule letter: Pad.fR, Pad.d1R_M2
RECOMMENDED = re.compile(r"\.[a-z0-9]+R(_|$)")


def st_drc(chip, st, log):
    sig = os.path.join(chip.build, "signoff")
    top = f"{chip.name}_chip"
    drc = f"{pdk()}/libs.tech/klayout/tech/drc"
    mp = os.environ.get("CHIPKIT_CORES", str(max(1, (os.cpu_count() or 2) - 1)))
    # density first: it is the rule set the fill scripts exist for, and it takes minutes, not an hour
    sh(f"cd {drc} && python3 run_drc.py --path={sig}/{top}.gds --topcell={top} --run_dir={sig}/drc_density "
       f"--density_only --mp={mp} --run_mode=deep", log, check=False)
    n, rules = drc_count(f"{sig}/drc_density")
    if n:
        metric(st.d, "density", ", ".join(f"{k} ({v})" for k, v in sorted(rules.items())))
        raise StageFail(f"density rules fail: {', '.join(sorted(rules))}")
    metric(st.d, "density", "clean")
    if os.environ.get("CHIPKIT_DRC") == "density":
        return "density clean (full DRC skipped: CHIPKIT_DRC=density)"
    sh(f"cd {drc} && python3 run_drc.py --path={sig}/{top}.gds --topcell={top} --run_dir={sig}/drc "
       f"--mp={mp} --run_mode=deep", log, check=False)
    n, rules = drc_count(f"{sig}/drc")
    req = {k: v for k, v in rules.items() if not RECOMMENDED.search(k)}
    rec = {k: v for k, v in rules.items() if RECOMMENDED.search(k)}
    metric(st.d, "DRC required rules", "clean" if not req else ", ".join(f"{k} ({v})" for k, v in sorted(req.items())))
    if rec:
        metric(st.d, "DRC recommended rules", ", ".join(f"{k} ({v})" for k, v in sorted(rec.items())))
    if req:
        raise StageFail(f"{sum(req.values())} DRC errors on {len(req)} required rules")
    return "clean on every required rule" + (f" ({sum(rec.values())} recommended-rule notes)" if rec else "")


def st_package(chip, st, log):
    ip = chip.ihp.get("ip_name", chip.name.upper())
    if not re.fullmatch(r"[A-Z]{2,4}\d{4}", ip):
        return "warn", f"set ihp.ip_name (e.g. TPU4572: 3-4 letter category + 4 digits) for an IHP Open-Silicon package"
    d = orfs_dirs(chip)
    sig = os.path.join(chip.build, "signoff")
    top = f"{chip.name}_chip"
    pk = os.path.join(chip.build, "package", f"IHP__{ip}")
    rel = os.path.join(pk, "release", "v.1.0.0")
    shutil.rmtree(pk, ignore_errors=True)
    for sub in ("gds", "netlist", "doc"):
        os.makedirs(os.path.join(rel, sub))
    os.makedirs(os.path.join(pk, "doc"))
    os.makedirs(os.path.join(pk, f"{ip}-main", "rtl"))
    os.makedirs(os.path.join(pk, "dependencies"))
    open(os.path.join(pk, "dependencies", ".gitkeep"), "w").close()
    gds = os.path.join(rel, "gds", f"{ip}.gds")
    sh(f"python3 {FLOW}/rename_top.py {sig}/{top}.gds {gds} {ip}", log)
    with open(gds, "rb") as fi, gzip.open(gds + ".gz", "wb") as fo:
        shutil.copyfileobj(fi, fo)
    os.remove(gds)
    sh(f"cd {rel}/gds && md5sum {ip}.gds.gz > {ip}.gds.md5", log)
    cdl = open(f"{sig}/{top}.cdl").read().replace(top, ip)
    open(os.path.join(rel, "netlist", f"{ip}.cdl"), "w").write(cdl)
    with open(os.path.join(d["results"], "6_final.v"), "rb") as fi, gzip.open(os.path.join(rel, "netlist", f"{ip}.v.gz"), "wb") as fo:
        fo.write(fi.read().replace(top.encode(), ip.encode()))
    for r in chip.rtl + [os.path.join(chip.build, "design", "rtl", f"{top}.v")]:
        shutil.copy(r, os.path.join(pk, f"{ip}-main", "rtl"))
    shutil.copy(os.path.join(chip.build, "design", "pinout.md"), os.path.join(rel, "doc"))
    png = os.path.join(chip.build, "report", "layout.png")
    if os.path.exists(png):
        shutil.copy(png, os.path.join(pk, "doc", "layout.png"))
    info = {"name": ip, "design_type": "D", "technology": "IHP", "unique_id": ip[-4:], "license": "Apache-2.0",
            "trl": int(chip.ihp.get("trl", 3)), "sealring_x": chip.sealring[0], "sealring_y": chip.sealring[1],
            "repository": chip.ihp.get("repository", f"https://github.com/<owner>/IHP__{ip}"),
            "pdk_version": f"IHP-Open-PDK {os.environ.get('PDK_COMMIT', 'see chipkit/docker/Dockerfile')}",
            "process": "SG13G2", "dependencies": {},
            "tools": {"ChipKit": "chipkit/docker image: OpenROAD-flow-scripts, KLayout 0.30.14, Icarus Verilog, cocotb"},
            "top_cell_name": ip,
            "release": {"version": "v.1.0.0", "gds": f"release/v.1.0.0/gds/{ip}.gds.gz",
                        "netlist": f"release/v.1.0.0/netlist/{ip}.cdl", "doc": "release/v.1.0.0/doc"}}
    json.dump(info, open(os.path.join(pk, "doc", "info.json"), "w"), indent=2)
    m = st.d.get("metrics", {})
    readme = [f"# IHP__{ip}: {chip.s.get('description', chip.name)}", "",
              f"Digital design in IHP SG13G2, die {chip.die[0]:.0f} x {chip.die[1]:.0f} um, "
              f"{chip.clock['mhz']} MHz. Built with ChipKit from `chip.yaml`.", "", "| Check | Result |", "| --- | --- |"]
    readme += [f"| {k} | {v} |" for k, v in m.items()]
    readme += ["", "Layout: `doc/layout.png`. Release files: `release/v.1.0.0/`.", ""]
    open(os.path.join(pk, "README.md"), "w").write("\n".join(readme))
    lic = os.path.join(os.path.dirname(HERE), "LICENSE")
    if os.path.exists(lic):
        shutil.copy(lic, pk)
    shutil.make_archive(pk, "zip", os.path.dirname(pk), os.path.basename(pk))
    return f"IHP__{ip} folder + zip in build/package"


RUNNERS = {"check": st_check, "sim": st_sim, "generate": st_generate, "synth": st_synth, "layout": st_layout,
           "fill": st_fill, "sta": st_sta, "lvs": st_lvs, "drc": st_drc, "package": st_package}


def run_stages(chip, stages):
    st = Status(chip)
    ok = True
    for s in stages:
        log = os.path.join(chip.build, "logs", f"{s}.log")
        if os.path.exists(log):
            os.remove(log)
        st.set(s, "running", log=log)
        print(f"== {s} ...", flush=True)
        t0 = time.time()
        try:
            r = RUNNERS[s](chip, st, log)
            state, summary = r if isinstance(r, tuple) else ("pass", r)
            st.set(s, state, summary=summary, log=log)
            print(f"   {state}: {summary} ({time.time() - t0:.0f} s)", flush=True)
        except (StageFail, SpecError) as e:
            detail = getattr(e, "detail", "")
            st.set(s, "fail", summary=str(getattr(e, "summary", e)), log=log)
            print(f"   FAIL: {getattr(e, 'summary', e)}\n{detail}", flush=True)
            ok = False
            break
    print(f"dashboard: {os.path.join(chip.build, 'report', 'index.html')}")
    return ok


# ---------------------------------------------------------------- docker hand-off
def inside_image():
    return os.path.isdir("/opt/IHP-Open-PDK") or os.environ.get("CHIPKIT_LOCAL") == "1"


def docker_reexec(argv, chip_dir):
    top = subprocess.run(["git", "-C", chip_dir, "rev-parse", "--show-toplevel"], capture_output=True, text=True).stdout.strip()
    roots = {r for r in (top or chip_dir, HERE) if r}
    mounts = []
    for r in sorted(roots):
        mounts += ["-v", f"{r}:{r}"]
    uid = f"{os.getuid()}:{os.getgid()}"
    cmd = (["docker", "run", "--rm", "-u", uid, "-e", "CHIPKIT_CORES"] + mounts +
           ["-w", os.getcwd(), IMAGE, "python3", os.path.join(HERE, "chipkit.py")] + argv)
    if shutil.which("docker") is None:
        sys.exit("ChipKit needs Docker (or run it inside the chipkit image)")
    if subprocess.run(["docker", "image", "inspect", IMAGE], capture_output=True).returncode:
        print(f"building the {IMAGE} image once (about 10 minutes) ...")
        subprocess.run(["docker", "build", "-t", IMAGE, os.path.join(HERE, "docker")], check=True)
    sys.exit(subprocess.run(cmd).returncode)


# ---------------------------------------------------------------- new chip template
TEMPLATE_YAML = """# ChipKit chip description. Edit this file, then: chipkit run chip.yaml
name: {name}                 # lower case; names files and the top cell
description: Example counter with an enable pin
top: {name}                  # your core Verilog module
process: ihp-sg13g2
die_mm: auto                 # or [width, height] in mm, pad ring included; auto = smallest that fits the pads
clock: {{port: clk, mhz: 50}}
rtl:
  - rtl/{name}.v
pins:                        # every core port; each becomes one pad (width: N makes N pads)
  clk:   {{dir: in}}
  rst_n: {{dir: in, async: true}}    # async: synchronised inside the core, not timed
  en:    {{dir: in, async: true}}
  count: {{dir: out, width: 4}}
tests:
  - {{kind: cocotb, module: test_{name}, dir: tests}}
flow:
  place_density: 0.65
ihp:
  ip_name: CNT0001           # IHP Open-Silicon name: category letters + 4 digits
"""

TEMPLATE_V = """// {name}: 4-bit counter with enable (ChipKit template)
`default_nettype none
module {name} (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       en,
    output reg  [3:0] count
);
    reg [1:0] rst_sync, en_sync;
    always @(posedge clk or negedge rst_n)
        if (!rst_n) rst_sync <= 2'b00; else rst_sync <= {{rst_sync[0], 1'b1}};
    always @(posedge clk) en_sync <= {{en_sync[0], en}};
    always @(posedge clk)
        if (!rst_sync[1]) count <= 4'd0;
        else if (en_sync[1]) count <= count + 4'd1;
endmodule
`default_nettype wire
"""

TEMPLATE_TEST = """# cocotb test for {name}: drive the core, compare with a Python reference model.
import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, RisingEdge


class Model:
    def __init__(self):
        self.count = 0
        self.pipe = [0, 0]          # en goes through a 2-flop synchroniser

    def step(self, en):
        if self.pipe[1]:
            self.count = (self.count + 1) % 16
        self.pipe = [en, self.pipe[0]]


@cocotb.test()
async def counts_when_enabled(dut):
    cocotb.start_soon(Clock(dut.clk, 20, unit="ns").start())
    dut.rst_n.value = 0
    dut.en.value = 0
    await ClockCycles(dut.clk, 3)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 3)
    m = Model()
    import random
    for _ in range(200):
        en = random.randint(0, 1)
        dut.en.value = en
        await RisingEdge(dut.clk)
        m.step(en)
        await cocotb.triggers.ReadOnly()
        assert int(dut.count.value) == m.count, f"count {{int(dut.count.value)}} != model {{m.count}}"
        await cocotb.triggers.FallingEdge(dut.clk)
"""


def cmd_new(d):
    name = re.sub(r"[^a-z0-9_]", "_", os.path.basename(os.path.abspath(d)).lower())
    for sub in ("rtl", "tests"):
        os.makedirs(os.path.join(d, sub), exist_ok=True)
    files = {"chip.yaml": TEMPLATE_YAML, f"rtl/{name}.v": TEMPLATE_V, f"tests/test_{name}.py": TEMPLATE_TEST}
    for f, t in files.items():
        p = os.path.join(d, f)
        if os.path.exists(p):
            sys.exit(f"{p} exists; not overwriting")
        open(p, "w").write(t.format(name=name))
    open(os.path.join(d, ".gitignore"), "w").write("build/\n__pycache__/\n")
    print(f"new chip in {d}: edit chip.yaml and rtl/, then: chipkit run {d}/chip.yaml")


def cmd_plan(chip):
    print(f"{chip.name}: die {chip.die_mm[0]} x {chip.die_mm[1]} mm{' (auto)' if chip.die_auto else ''} = {chip.die[0]} x {chip.die[1]} um, core {chip.core} ({chip.core_area_mm2:.3f} mm2), "
          f"seal ring {chip.sealring[0]} x {chip.sealring[1]} um, clock {chip.clock['mhz']} MHz ({chip.period} ns)")
    for s in SIDES:
        print(f"  {s:5s}: {' '.join(chip.side_pads[s])}")


def main():
    ap = argparse.ArgumentParser(prog="chipkit", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("cmd", choices=["new", "run", "plan", "report"])
    ap.add_argument("target", help="chip.yaml (or a folder for 'new')")
    ap.add_argument("stages", nargs="*", help="stages to run (default all); 'synth-' = synth and everything after")
    a = ap.parse_args()
    if a.cmd == "new":
        return cmd_new(a.target)
    try:
        chip = Chip(a.target)
    except SpecError as e:
        sys.exit(f"chip.yaml: {e}")
    if a.cmd == "plan":
        return cmd_plan(chip)
    if a.cmd == "report":
        return write_report(chip, Status(chip).d)
    stages = []
    for s in a.stages or STAGES:
        if s.endswith("-"):
            stages += STAGES[STAGES.index(s[:-1]):]
        elif s in STAGES:
            stages.append(s)
        else:
            sys.exit(f"unknown stage {s}; stages: {' '.join(STAGES)}")
    if not inside_image():
        docker_reexec(sys.argv[1:], chip.dir)
    sys.exit(0 if run_stages(chip, stages) else 1)


if __name__ == "__main__":
    main()
