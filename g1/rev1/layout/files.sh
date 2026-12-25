#!/usr/bin/env bash
# Source list of the chip for the 130 nm layout, in build/layout/chip.f: the same
# files as the simulation, with IHP's SRAM blocks for the caches and the CPU's
# register files as flip-flops instead of FPGA memories.
set -euo pipefail
cd "$(dirname "$0")/.."; O=build/layout; mkdir -p "$O"
sed 's/FpgaEn: bit.(1)/FpgaEn: bit'"'"'(0)/' rtl/g1r1_cva6_config_pkg.sv > "$O/g1r1_cva6_config_pkg.sv"
grep -q "FpgaEn: bit'(0)" "$O/g1r1_cva6_config_pkg.sv"
{
  sed -e "s|^.*rtl/g1r1_cva6_config_pkg.sv|$PWD/$O/g1r1_cva6_config_pkg.sv|" \
      -e '/macros\/behav\/hpdcache_sram_1rw.sv/d' -e '/macros\/behav\/hpdcache_sram_wbyteenable_1rw.sv/d' build/cva6.f
  echo "$PWD/layout/ihp130_sram.sv"
} > "$O/cva6.f"
