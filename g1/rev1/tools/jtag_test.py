#!/usr/bin/env python3
"""jtag_test.py: checks the debug port with OpenOCD and GDB, as on a real chip. Run by `make jtag-test`.
Three simulated chips run the self test at the same time, two of them signed with leave to debug. On one, OpenOCD stops the CPU, looks at
registers and memory, steps and resets it. On the other, GDB loads the program again through the
port and stops at a breakpoint. The third is locked and must refuse. About three minutes."""
import os, re, shutil, subprocess, sys, threading, time

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../build"))
GDB = shutil.which("gdb-multiarch") or shutil.which("riscv64-unknown-elf-gdb") or sys.exit("no RISC-V gdb found")
bad = 0

def check(what, ok, got=""):
    global bad
    print(("ok    " if ok else "FAIL  ") + what + ("" if ok else f": {got}"), flush=True); bad += not ok

def chip(port, name, *leave):
    subprocess.run([sys.executable, "../scripts/mkboot.py", "--header", name + ".sig", "0x80000000:tests-1.bin", *leave], check=True)
    p = subprocess.Popen(["./g1r1sim", "--strap", "2", "--no-usb", "--no-modem", "--load", "0x80000000", "tests-1.bin", "--load", "0x87FFE000", name + ".sig",
                          "--max-cycles", "400000000", "--jtag", str(port)], stdout=open(name, "w"), stderr=subprocess.STDOUT)
    for _ in range(1200):                    # until the boot ROM has checked the program and started it
        time.sleep(1)
        if re.search(r"bytes \w+\r?\n[^\n]+\n", open(name, errors="replace").read()): return p
    p.kill(); raise RuntimeError("the program did not start")

def openocd(port, *cmds):
    ports = ["-c", f"set PORT {port}; gdb_port {port + 1}; tcl_port disabled; telnet_port disabled"]
    return ["openocd", *ports, "-f", "../tools/openocd.cfg"] + sum((["-c", c] for c in cmds), [])

def with_openocd():
    sim = chip(9824, "jtag-sim-1.log", "--debug")
    try:
        log = subprocess.run(openocd(9824, "halt", "mww 0x83000000 0x12345678", "echo [mdw 0x83000000]", "echo [mdw 0x10100004]",
            "mwb 0x83000001 0xAB", "echo [mdw 0x83000000]", "echo [reg s11 0xCAFEF00D12345678]", "echo [reg s11]",
            "reset halt", "echo [reg pc]", "step", "echo [reg pc]", "resume", "sleep 300", "halt", "echo [reg pc]", "shutdown"),
            capture_output=True, text=True, timeout=400).stderr
    finally:
        sim.kill()
    open("jtag-openocd.log", "w").write(log)
    pcs = [int(x, 16) for x in re.findall(r"^pc \(/64\): (0x\w+)", log, re.M)]
    check("chip found, one 64-bit CPU", "XLEN=64, misa=0x800000000014112f" in log)
    check("memory written and read back", "0x83000000: 12345678" in log)
    check("one byte written", "0x83000000: 1234ab78" in log)
    check("device register read", "0x10100004: 01474741" in log)
    check("CPU register written and read", log.count("0xcafef00d12345678") >= 2)
    check("reset stops at the boot ROM", len(pcs) == 3 and pcs[0] == 0x10000, pcs)
    check("one step", len(pcs) == 3 and 0 < pcs[1] - pcs[0] <= 4, pcs)
    check("runs on after resume", len(pcs) == 3 and pcs[2] != pcs[1], pcs)

def with_gdb():
    sim = chip(9834, "jtag-sim-2.log", "--debug")
    ocd = subprocess.Popen(openocd(9834), stdout=open("jtag-gdb-openocd.log", "w"), stderr=subprocess.STDOUT)
    try:
        time.sleep(8)
        cmds = ["set remotetimeout 200", "set arch riscv:rv64", "target remote :9835", "load", "compare-sections .text", "break eq",
                "continue", "x/s what", "bt 3", "continue", "x/s what", "kill"]
        with open("jtag-gdb.log", "w") as f:
            subprocess.run([GDB, "-batch"] + sum((["-ex", c] for c in cmds), []) + ["tests-1.elf"], stdout=f, stderr=subprocess.STDOUT, timeout=400)
    finally:
        ocd.kill(); sim.kill()
    o = open("jtag-gdb.log").read()
    check("GDB loads a program", "Start address" in o and "matched" in o, o[-400:])
    check("GDB stops at a breakpoint", '"misa RV64GC"' in o and "main ()" in o, o[-400:])
    check("GDB goes on to the next one", len(re.findall(r"^Breakpoint 1.*eq", o, re.M)) >= 3, o[-400:])

def with_lock():
    sim = chip(9844, "jtag-sim-3.log")
    try:
        log = subprocess.run(openocd(9844, "init", "halt", "echo [mdw 0x80000000]", "shutdown"), capture_output=True, text=True, timeout=200).stderr
        time.sleep(5); alive = sim.poll() is None or "RESULT: PASS" in open("jtag-sim-3.log", errors="replace").read()
    finally:
        sim.kill()
    open("jtag-locked.log", "w").write(log)
    check("locked chip: identity can be read", "0x0a610001" in log, log[-400:])
    check("locked chip: no access to CPU and memory", "XLEN" not in log and "0x80000000:" not in log and "rror" in log, log[-400:])
    check("locked chip: the program runs on", alive)

def guard(f):
    try: f()
    except Exception as e: check(f.__name__, False, e)

ts = [threading.Thread(target=guard, args=(f,)) for f in (with_openocd, with_gdb, with_lock)]
for t in ts: t.start()
for t in ts: t.join()
print("RESULT:", "FAIL" if bad else "PASS")
sys.exit(bad != 0)
