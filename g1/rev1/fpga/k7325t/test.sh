#!/usr/bin/env bash
# The two new blocks alone: memory bridge (with LiteDRAM and its DDR3 model) and HDMI. Half a minute.
set -euo pipefail
cd "$(dirname "$0")/../../build/fpga"; S=$PWD/../../fpga/k7325t
CXX=$(command -v clang++ || echo g++)
V=(verilator --cc --exe --build -j 4 -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-lint -Wno-style -MAKEFLAGS "CXX=$CXX LINK=$CXX OPT_FAST=-O3")
[[ $CXX == *clang* ]] && V+=(--compiler clang)
"${V[@]}" --top-module bridge_top --Mdir bridge.obj -o ../bridge_tb litedram_sim/gateware/litedram_sim.v $S/g1r1_litedram.sv $S/sim/litedram_model.sv $S/sim/bridge_tb.cpp > bridge.log 2>&1 || { grep rror bridge.log; exit 1; }
"${V[@]}" --top-module g1r1_hdmi --Mdir hdmi.obj -o ../hdmi_tb $S/g1r1_hdmi.sv $S/sim/hdmi_tb.cpp > hdmi.log 2>&1 || { grep rror hdmi.log; exit 1; }
./bridge_tb; for h in 16129 20833 10417; do ./hdmi_tb $h; done     # chip at 31, 24 and 48 MHz
