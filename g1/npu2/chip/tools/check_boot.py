"""Compare what Aurora OS printed (boot.log) with TensorFlow Lite (expect.txt)."""
import pathlib, re, sys
b = pathlib.Path(sys.argv[1]); log = (b / (sys.argv[2] if len(sys.argv) > 2 else "boot.log")).read_text(errors="replace")
got = re.findall(r"(Yes, I think there [^\n]*|I see no person)[^\n]*\s+\[NPU2: best score (-?\d+) of at least -?\d+, (\d+) places, (\d+) clocks\]", log)
want = [l.split() for l in (b / "expect.txt").read_text().splitlines()]
bad = len(got) != len(want)
for (say, best, n, clk), (wbest, wn, label, name) in zip(got, want):
    same = best == wbest and int(n) == min(int(wn), 6) and (say[0] == "Y") == (n != "0"); bad |= not same
    print(f"{name}: {say.strip()} (score {best}, {n} places), {clk} clocks, " + ("same as TensorFlow Lite" if same else f"WRONG, expected {wbest}, {wn}") + ("" if (wn != "0") == (label == "1") else "; the network itself is wrong here"))
sys.exit("FAIL" if bad else print("PASS"))
