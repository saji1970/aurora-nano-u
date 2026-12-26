#!/usr/bin/env python3
"""Run the cell-search firmware on every test signal in a directory and check the result."""
import argparse
import collections
import concurrent.futures as cf
import glob
import os
import subprocess
import sys


def run(build, iq):
    p = subprocess.run(["./g1sim", "--load", "0x80000000", "cell.bin", "--max-cycles", "60000000", "--iq", iq],
                       cwd=build, capture_output=True, text=True)
    lines = p.stdout.strip().splitlines() or ["(no output)"]
    want = open(iq[:-3] + ".txt").read().strip()
    return os.path.basename(iq)[:-3], p.returncode == 0 and lines[0] == want, lines, want


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("build")
    ap.add_argument("cases")
    ap.add_argument("--by-snr", action="store_true")
    a = ap.parse_args()
    files = sorted(glob.glob(os.path.join(os.path.abspath(a.cases), "*.iq")))
    with cf.ThreadPoolExecutor(os.cpu_count()) as ex:
        res = list(ex.map(lambda f: run(a.build, f), files))
    if a.by_snr:
        # misses are expected at low signal levels; a wrong cell reported as good never is
        tally, wrong = collections.OrderedDict(), 0
        for name, ok, lines, _ in res:
            snr = float(name.split("_")[0][3:])
            n = tally.setdefault(snr, [0, 0]); n[0] += ok; n[1] += 1
            wrong += (not ok and lines[0].startswith("PCI="))
            if not ok:
                print("  miss", name, lines[0])
        for snr in sorted(tally, reverse=True):
            print("SNR %+5.1f dB: %d of %d cells decoded" % (snr, *tally[snr]))
        print("wrong decodes reported as good: %d" % wrong)
        sys.exit(1 if wrong or not files else 0)
    for name, ok, lines, want in res:
        print("%-8s %s  %s" % (name, "PASS" if ok else "FAIL", lines[0]))
        for extra in lines[1:]:
            print("              " + extra)
        if not ok:
            print("         expected " + want)
    sys.exit(0 if files and all(r[1] for r in res) else 1)


if __name__ == "__main__":
    main()
