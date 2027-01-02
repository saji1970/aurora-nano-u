#!/usr/bin/env bash
# Yosys: the board design to Xilinx 7-series cells, build/fpga/top.json. About 20 minutes.
# Needs Yosys with the slang front end; the OpenROAD flow image has both:
#   docker run --rm -v <repo>:<repo> openroad/orfs <repo>/g1/rev1/fpga/k7325t/synth.sh
set -euo pipefail
cd "$(dirname "$0")/../.."; O=build/fpga
Y=$(command -v yosys || echo /OpenROAD-flow-scripts/tools/install/yosys/bin/yosys)
# the debug module has a block with two resets one after the other, which Yosys does not take: join them, as in layout/files.sh
python3 - build/cva6/corev_apu/riscv-dbg/src/dm_mem.sv $O/dm_mem.sv <<'P'
import re, sys
s, n = re.subn(r"(cmd_hartsel_q <= '0;)\s+end else begin\s+(cmd_hartsel_q <= cmd_hartsel_d;)\s+end\s+if \(!rst_ni\) begin(.*?)end else begin",
               r"\1\3end else begin\n      \2", open(sys.argv[1]).read(), count=1, flags=re.S)
assert n == 1; open(sys.argv[2], "w").write(s)
P
sed "s|^.*riscv-dbg/src/dm_mem.sv|$O/dm_mem.sv|" build/cva6.f > $O/cva6.f
LD=$O/litedram_k7/gateware; cp $LD/*.init .
trap 'rm -f litedram_k7_*.init' EXIT
cat > $O/synth.ys <<Y
read_verilog -DCHIP_MHZ=${MHZ:-31} $LD/litedram_k7.v $O/VexRiscv_Min.v fpga/k7325t/k7_cells.v
read_slang --extern-modules --top aurora_k7_top -G CHIP_MHZ=${MHZ:-31} -f $O/cva6.f $(make -s print-rtl) rtl/g1r1_uart_line.sv fpga/k7325t/g1r1_litedram.sv fpga/k7325t/g1r1_hdmi.sv fpga/k7325t/aurora_k7_top.sv --allow-use-before-declare --ignore-assertions --ignore-initial
read_verilog -lib +/xilinx/cells_sim.v +/xilinx/cells_xtra.v
hierarchy -check -top aurora_k7_top
synth_xilinx -family xc7 -flatten -abc9 -nodsp_disabled -top aurora_k7_top
tee -o $O/synth.stat stat -tech xilinx
write_json $O/top.json
Y
sed -i 's/ -nodsp_disabled//' $O/synth.ys
"$Y" -m slang -q -l $O/synth.log $O/synth.ys
tail -60 $O/synth.stat
