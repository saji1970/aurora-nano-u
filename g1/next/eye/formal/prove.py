"""Runs both proofs: cone.py on the whole eye, gate.sby on the pixel gate. Needs pip: yowasp-yosys z3-solver"""
import os, pathlib, shutil, subprocess, sys, tempfile
HERE = pathlib.Path(__file__).resolve().parent; B = HERE.parent / "build"; B.mkdir(exist_ok=True)
bad = subprocess.run([sys.executable, HERE / "cone.py"]).returncode
work = pathlib.Path(tempfile.mkdtemp(prefix="gate-", dir=B)); tools = work / "bin"; tools.mkdir()
for x in ("yosys", "yosys-smtbmc", "yosys-witness"): (tools / x).symlink_to(shutil.which("yowasp-" + x))
r = subprocess.run(["yowasp-sby", "--prefix", str(work / "run"), "gate.sby"], cwd=HERE, capture_output=True, text=True, env={**os.environ, "PATH": f"{tools}:{os.environ['PATH']}"})
print("\n".join(l for l in (r.stdout + r.stderr).splitlines() if "summary" in l or "DONE" in l or "ERROR" in l))
bad |= r.returncode
sys.exit("FAIL" if bad else print("PASS: the gate is proved, and the check without the assumption fails as it must"))
