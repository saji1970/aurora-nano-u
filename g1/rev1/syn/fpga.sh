#!/usr/bin/env bash
# Size of the SoC on a Xilinx 7-series FPGA (Yosys, no place and route). Needs
# Yosys with the slang front end; the OpenROAD flow image has both:
#   docker run --rm -v <repo>:<repo> openroad/orfs <repo>/g1/rev1/syn/fpga.sh
set -euo pipefail
cd "$(dirname "$0")/.."; mkdir -p build/syn
Y=$(command -v yosys || echo /OpenROAD-flow-scripts/tools/install/yosys/bin/yosys)
RTL="$(make -s print-rtl)"
cat > build/syn/fpga.ys <<Y
read_slang --keep-hierarchy --top aurora_g1r1_soc -G BOOTROM_FILE="build/bootrom.hex" -f build/cva6.f $RTL --allow-use-before-declare --ignore-assertions --ignore-initial
synth_xilinx -family xc7 -top aurora_g1r1_soc -run begin:map_ffs
stat
synth_xilinx -family xc7 -top aurora_g1r1_soc -run map_ffs:check
tee -o build/syn/fpga.stat stat -tech xilinx
Y
"$Y" -m slang -q -l build/syn/fpga.log build/syn/fpga.ys
tail -60 build/syn/fpga.stat
