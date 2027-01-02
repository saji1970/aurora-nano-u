#!/usr/bin/env python3
"""Holds conversations with Aurora OS, built for this computer, and checks the answers.
Usage: talk.py PROGRAM SCRIPT... [--show]    (from make talk-test)
In a script "> " is what the wearer says and "< " a pattern that the answer must hold; "<! " one that
it must not. "---" starts Aurora afresh with empty storage, "--- keep" keeps the storage."""
import os, pathlib, pty, re, select, shutil, subprocess, sys, tempfile, time
here = pathlib.Path(__file__).resolve().parent; rev1 = here.parents[2]
show = "--show" in sys.argv; prog, *scripts = [a for a in sys.argv[1:] if a != "--show"]
prog = os.path.abspath(prog)

class Aurora:
    def __init__(s, work):
        s.work = work; (work / "data/photos").mkdir(parents=True, exist_ok=True)
        for n in ("lang", "speech"):
            if not (work / f"{n}.net").exists(): (work / f"{n}.net").symlink_to(rev1 / n / f"{n}.net")
        # the emulator's modem, on a pair of pseudo terminals instead of a socket
        a, b = pty.openpty(); link = work / "modem"; link.unlink(missing_ok=True); link.symlink_to(os.ttyname(b))
        import tty; tty.setraw(a); tty.setraw(b)
        code = (rev1 / "sw/emulator/modem.py").read_text()
        code = re.sub(r"srv = .*\ncon, _ = .*\n", "import os\nclass C:\n    def sendall(s, b): os.write(int(sys.argv[1]), b)\n    def recv(s, n): return os.read(int(sys.argv[1]), n)\ncon = C()\n", code)
        s.modem = subprocess.Popen([sys.executable, "-c", code, str(a)], pass_fds=[a], stdout=open(work / "modem.log", "a"), stderr=subprocess.STDOUT, env={**os.environ, "TZ": "UTC"})
        s.centre = subprocess.Popen([sys.executable, rev1 / "tools/command_centre.py", "--port", "18476", "--dir", str(work / "centre"), "--say", "Unit 2 is at the north gate."], stdout=open(work / "centre.log", "a"), stderr=subprocess.STDOUT)
        (work / "data/command-centre.txt").write_text("127.0.0.1 18476\n"); time.sleep(.4)
        s.p = subprocess.Popen([prog], cwd=work, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env={**os.environ, "AURORA_APPS": str(rev1 / "sw/apps"), "ASAN_OPTIONS": "detect_leaks=0"})
        os.set_blocking(s.p.stdout.fileno(), False); s.fds = (a, b)
        s.first = s.read()
    def read(s, limit=20):
        out, end = b"", time.time() + limit
        while not out.endswith(b"aurora> ") and time.time() < end:
            if select.select([s.p.stdout], [], [], .2)[0]:
                d = s.p.stdout.read()
                if not d: break
                out += d
        t = out.decode("utf-8", "replace")
        return t[:-8] if t.endswith("aurora> ") else t + "\n(NO PROMPT)"
    def say(s, line): s.p.stdin.write(line.encode() + b"\n"); s.p.stdin.flush(); return s.read()
    def close(s):
        for p in (s.p, s.modem, s.centre): p.kill(); p.wait()
        for f in s.fds: os.close(f)

bad = total = 0
for script in scripts:
    a, work, answer, told = None, None, "", ""
    for n, l in enumerate([*open(script), "---"], 1):
        l = l.rstrip("\n")
        if l.startswith("---"):
            if a: a.close()
            if work and "keep" not in l: shutil.rmtree(work)
            if n == len(open(script).readlines()) + 1: break
            if "keep" not in l: work = pathlib.Path(tempfile.mkdtemp()); work.chmod(0o711)
            a = Aurora(work); answer, told = a.first, "(start)"
            if show: print("\n" + answer)
        elif l[:2] == "> ":
            if l.startswith("> (wait"): time.sleep(float(l[8:-1])); answer = a.read(5); told = l[2:]
            else: told = l[2:]; answer = a.say(told)
            if show: print("You:", told); print("   ", "\n    ".join(answer.strip().split("\n")))
        elif l[:2] in ("< ", "<!"):
            total += 1; no = l[1] == "!"; pat = l[3:] if no else l[2:]
            if bool(re.search(pat, answer, re.I | re.S)) == no:
                bad += 1; print(f"{script}:{n}: after {told!r}: {'unexpected' if no else 'no'} {pat!r} in:\n    " + "\n    ".join(answer.strip().split("\n")))
print(f"{total - bad} of {total} answers as expected")
sys.exit(bad > 0)
