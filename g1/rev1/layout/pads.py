#!/usr/bin/env python3
"""IHP's open 3.3 V pads, simulated with their transistor models at lower pad voltages.
Run it with layout/pads.sh, in an image that has ngspice and the compiled SG13G2 models.
Checks a pad as output (CLOAD) and as input at the RAM bus speed: 50 MHz clock, 10 ns
per bit, and at slower ones. Results: layout/pads.csv."""
import subprocess, sys, re, itertools, os
from concurrent.futures import ThreadPoolExecutor
P = "/foss/pdks/ihp-sg13g2"
CLOAD = "20p"
corner = {   # process, core voltage, temperature, pad voltage tolerance
    "typical":  ("tt", "typ", "tt", 1.20, 25, 1.00),
    "slow hot": ("ss", "wcs", "ss", 1.08, 125, 0.94),
    "slow cold": ("ss", "wcs", "ss", 1.08, -40, 0.94),
    "slow 85 C": ("ss", "wcs", "ss", 1.08, 85, 0.94),
    "fast cold": ("ff", "bcs", "ff", 1.32, -40, 1.06),
    "weak P":   ("sf", "typ", "tt", 1.08, -40, 0.94),
    "weak N":   ("fs", "typ", "tt", 1.08, -40, 0.94),
}
def deck(cname, vio, cell, bit=10, par=1):
    m, r, d, vdd, t, tol = corner[cname]; io = vio * tol
    return f"""pads {cname} {vio} {cell}
.lib {P}/libs.tech/ngspice/models/cornerMOSlv.lib mos_{m}
.lib {P}/libs.tech/ngspice/models/cornerMOShv.lib mos_{m}
.lib {P}/libs.tech/ngspice/models/cornerRES.lib res_{r}
.lib {P}/libs.tech/ngspice/models/cornerDIO.lib dio_{d}
.include {P}/libs.ref/sg13g2_io/spice/sg13g2_io.spice
.temp {t}
.options gmin=1e-10 reltol=2e-3 method=gear
Vsub sub! 0 0
Vdd vdd 0 {vdd}
Vio iovdd 0 {io}
Vc c 0 pulse(0 {vdd} 5n 0.2n 0.2n {bit-.2}n {2*bit}n)
Xo pado c p2o en vdd 0 iovdd 0 {cell}
{"Xo2 pado c p2o2 en vdd 0 iovdd 0 "+cell if par > 1 else "*"}
Ven en 0 {vdd}
Cl pado 0 {CLOAD}
Cp p2o 0 20f
Vp padi 0 pulse(0 {io} 5n 1n 1n {bit-1}n {2*bit}n)
Xi padi core vdd 0 iovdd 0 sg13g2_IOPadIn
Ci core 0 20f
.tran 0.05n {6.5*bit}n
.control
run
meas tran our  trig v(c) val={vdd/2} rise=2 targ v(pado) val={io/2} rise=2
meas tran ouf  trig v(c) val={vdd/2} fall=2 targ v(pado) val={io/2} fall=2
meas tran trr  trig v(pado) val={io*.2} rise=2 targ v(pado) val={io*.8} rise=2
meas tran trf  trig v(pado) val={io*.8} fall=2 targ v(pado) val={io*.2} fall=2
meas tran inr  trig v(padi) val={io/2} rise=2 targ v(core) val={vdd/2} rise=2
meas tran inf  trig v(padi) val={io/2} fall=2 targ v(core) val={vdd/2} fall=2
meas tran hi   max v(core) from={3*bit}n to={6*bit}n
meas tran lo   min v(core) from={3*bit}n to={6*bit}n
meas tran phi  max v(pado) from={3*bit}n to={6*bit}n
meas tran plo  min v(pado) from={3*bit}n to={6*bit}n
quit
.endc
.end
"""
def run(job):
    c, v, cell = job[:3]; n = f"/tmp/{abs(hash(job))}.cir"; open(n, "w").write(deck(*job))
    o = subprocess.run(["ngspice", "-b", n], capture_output=True, text=True, timeout=400); t = o.stdout + o.stderr
    r = {k: float(x) for k, x in re.findall(r"^(\w+)\s+=\s+([-\d.e+]+)", t, re.M)}
    if len(r) < 10: open(f"/out/fail_{c}_{v}.log".replace(" ", "_"), "w").write(t)
    return job, r
jobs = [(c, v, "sg13g2_IOPadInOut30mA", 10, 1) for v in (3.3, 2.5, 1.8) for c in corner if (c, v) not in (("slow hot", 1.8), ("slow 85 C", 1.8))]
jobs += [(c, 1.8, "sg13g2_IOPadInOut30mA", b, p) for c in ("slow hot", "slow 85 C") for b, p in ((10, 1), (10, 2), (12.5, 1), (20, 1))]
jobs += [(c, 1.8, "sg13g2_IOPadInOut16mA", 20, 1) for c in ("slow hot", "slow 85 C", "slow cold", "typical", "weak N", "weak P")]
jobs += [("slow hot", 1.8, "sg13g2_IOPadInOut4mA", 100, 1)]
os.chdir("/tmp")
with ThreadPoolExecutor(3) as ex: res = list(ex.map(run, jobs))
print("cell,pad supply V,corner,ns per bit,pads in parallel,out rise ns,out fall ns,in rise ns,in fall ns,high,low,works")
for (c, v, cell, b, p), r in res:
    vdd, tol = corner[c][3], corner[c][5]; g = lambda k: f"{r[k]*1e9:.2f}" if k in r else "-"
    ok = "phi" in r and r["phi"] > .9*v*tol and r["plo"] < .1*v*tol and r["hi"] > .9*vdd
    print(cell[9:], v, c, b, p, g("our"), g("ouf"), g("inr"), g("inf"), round(r.get("phi",0)/(v*tol),2), round(r.get("plo",9)/(v*tol),2), "yes" if ok else "NO", sep=",")
