#!/usr/bin/env bash
# The simulated chip on LiteDRAM with its DDR3 model: build/g1r1sim-ddr, same options as build/g1r1sim.
set -euo pipefail
cd "$(dirname "$0")/../.."; O=build/g1r1sim-ddr
CXX=$(command -v clang++ || echo g++)
verilator --cc --exe --build -j 4 -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK \
  --top-module g1r1_sim_top --Mdir $O.obj -o ../$(basename $O) -CFLAGS -march=native -CFLAGS "$(pkg-config --cflags slirp)" -LDFLAGS "$(pkg-config --libs slirp)" \
  $([[ $CXX == *clang* ]] && echo --compiler clang) -MAKEFLAGS "CXX=$CXX LINK=$CXX OPT_FAST=-O3 OPT_SLOW=-O1" \
  build/cva6/verilator_config.vlt -f build/cva6.f $(make -s print-rtl) build/fpga/litedram_sim/gateware/litedram_sim.v \
  fpga/k7325t/g1r1_litedram.sv fpga/k7325t/sim/litedram_model.sv fpga/k7325t/sim/ddr_sim_top.sv "$PWD/sim/g1r1_tb.cpp" > $O.log 2>&1 || { grep -E 'rror' $O.log | head -30; exit 1; }
