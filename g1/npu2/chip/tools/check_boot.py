"""Compare the scores Aurora OS printed (boot.log) with TensorFlow Lite (expect.txt)."""
import pathlib, re, sys
b = pathlib.Path(sys.argv[1]); log = (b / (sys.argv[2] if len(sys.argv) > 2 else "boot.log")).read_text(errors="replace")
got = re.findall(r"(Yes, I think|I see no person)[^\n]*\s+\[NPU2: no person (-?\d+), person (-?\d+), (\d+) clocks\]", log)
want = [l.split() for l in (b / "expect.txt").read_text().splitlines()]
bad = len(got) != len(want)
for (say, no, yes, clk), (wn, wy, label, name) in zip(got, want):
    same = (no, yes) == (wn, wy) and (say[0] == "Y") == (int(yes) > int(no)); bad |= not same
    print(f"{name}: {say} ({no} {yes}), {clk} clocks, " + ("same as TensorFlow Lite" if same else f"WRONG, expected {wn} {wy}") + ("" if (int(wy) > int(wn)) == (label == "1") else "; the network itself is wrong here"))
sys.exit("FAIL" if bad else print("PASS"))
