#!/usr/bin/env bash
# Source list of the chip for the 130 nm layout, in build/layout: the same files as
# the simulation, with IHP's SRAM blocks for the caches, the CPU's register files as
# flip-flops instead of FPGA memories, and the boot ROM as logic.
set -euo pipefail
cd "$(dirname "$0")/.."; O=build/layout; mkdir -p "$O"
sed 's/FpgaEn: bit.(1)/FpgaEn: bit'"'"'(0)/' rtl/g1r1_cva6_config_pkg.sv > "$O/g1r1_cva6_config_pkg.sv"
grep -q "FpgaEn: bit'(0)" "$O/g1r1_cva6_config_pkg.sv"
# one block of the debug module has two resets one after the other, which Yosys does not take: join them
python3 - build/cva6/corev_apu/riscv-dbg/src/dm_mem.sv "$O/dm_mem.sv" <<'P'
import re, sys
s, n = re.subn(r"(cmd_hartsel_q <= '0;)\s+end else begin\s+(cmd_hartsel_q <= cmd_hartsel_d;)\s+end\s+if \(!rst_ni\) begin(.*?)end else begin",
               r"\1\3end else begin\n      \2", open(sys.argv[1]).read(), count=1, flags=re.S)
assert n == 1; open(sys.argv[2], "w").write(s)
P
{
  sed -e "s|^.*rtl/g1r1_cva6_config_pkg.sv|$PWD/$O/g1r1_cva6_config_pkg.sv|" \
      -e "s|^.*riscv-dbg/src/dm_mem.sv|$PWD/$O/dm_mem.sv|" \
      -e '/macros\/behav\/hpdcache_sram_1rw.sv/d' -e '/macros\/behav\/hpdcache_sram_wbyteenable_1rw.sv/d' \
      -e '/util\/tc_sram_wrapper/d' -e '/src\/rtl\/tc_sram.sv/d' build/cva6.f
  echo "$PWD/layout/ihp130_sram.sv"
} > "$O/cva6.f"
python3 layout/rtl.py "$O" $(make -s print-rtl) > "$O/rtl.txt"
