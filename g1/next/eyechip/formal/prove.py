"""Runs the proofs, side by side: cone.py on the whole chip, gate.sby on the pixel gate, shut.sby on the start-up. Needs pip: yowasp-yosys z3-solver"""
import concurrent.futures, os, pathlib, shutil, subprocess, sys, tempfile
HERE = pathlib.Path(__file__).resolve().parent; B = HERE.parent / "build"; B.mkdir(exist_ok=True)
work = pathlib.Path(tempfile.mkdtemp(prefix="proof-", dir=B)); tools = work / "bin"; tools.mkdir()
for x in ("yosys", "yosys-smtbmc", "yosys-witness"): (tools / x).symlink_to(shutil.which("yowasp-" + x))
def sby(n): return subprocess.run(["yowasp-sby", "--prefix", str(work / n), n + ".sby"], cwd=HERE, capture_output=True, text=True, env={**os.environ, "PATH": f"{tools}:{os.environ['PATH']}"})
with concurrent.futures.ThreadPoolExecutor(3) as e:
    jobs = {"cone": e.submit(subprocess.run, [sys.executable, HERE / "cone.py"], capture_output=True, text=True), "gate": e.submit(sby, "gate"), "shut": e.submit(sby, "shut")}
bad = 0
for n, j in jobs.items():
    r = j.result(); bad |= r.returncode; t = (r.stdout + r.stderr).splitlines(); print("\n".join(t if n == "cone" else [l for l in t if "summary" in l or "DONE" in l or "ERROR" in l or "rror:" in l]))
sys.exit("FAIL" if bad else print("PASS: pins, gate and start-up are proved; the check without the assumption fails as it must"))
