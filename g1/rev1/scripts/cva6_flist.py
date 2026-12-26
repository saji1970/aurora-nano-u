#!/usr/bin/env python3
"""Print the CVA6 file list with the Aurora configuration package in place of
the upstream target's. Usage: cva6_flist.py CVA6_DIR CONFIG_PKG"""
import os, sys
root, cfg = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
hpd = root + "/core/cache_subsystem/hpdcache"
# simulation-only or unused-top files that Verilator does not need
SKIP = ("instr_tracer", "cva6_example_", "l15")
KEEP = ("dummy_l15_pkg", "instr_tracer_pkg", "hpdcache_to_l15", "hpdcache_l15", "l15_adapter")

def walk(path):
    for line in open(path):
        line = line.split("//")[0].strip() if not line.strip().startswith("$") else line.strip()
        if not line:
            continue
        line = line.replace("${CVA6_REPO_DIR}", root).replace("${HPDCACHE_DIR}", hpd)
        if line.startswith("-F"):
            yield from walk(line.split()[1])
        elif "${TARGET_CFG}" in line:
            yield cfg
        elif any(s in line for s in SKIP) and not any(k in line for k in KEEP):
            continue
        else:
            yield line
# the debug module and what it needs, for rtl/g1r1_debug.sv
cc, dbg = root + "/vendor/pulp-platform/common_cells/src/", root + "/corev_apu/riscv-dbg/"
DEBUG = [root + "/vendor/pulp-platform/tech_cells_generic/src/rtl/tc_clk.sv"] + \
    [cc + f + ".sv" for f in ("sync", "cdc_reset_ctrlr_pkg", "cdc_4phase", "cdc_reset_ctrlr", "cdc_2phase_clearable")] + \
    [dbg + f + ".sv" for f in ("src/dm_pkg", "debug_rom/debug_rom", "debug_rom/debug_rom_one_scratch", "src/dm_csrs", "src/dm_mem", "src/dm_sba",
                               "src/dm_top", "src/dmi_cdc", "src/dmi_jtag_tap", "src/dmi_jtag")]
print("\n".join(dict.fromkeys(list(walk(root + "/core/Flist.cva6")) + DEBUG)))
