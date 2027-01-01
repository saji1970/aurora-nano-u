#!/usr/bin/env bash
# The simulated chip on LiteDRAM with its DDR3 model: build/g1r1sim-ddr, same options as build/g1r1sim.
set -euo pipefail
cd "$(dirname "$0")/../.."; O=build/g1r1sim-ddr
MHZ=${MHZ:-31}
# the harness has one clock for chip and USB. Here USB keeps its 48 MHz while the chip runs at MHZ
mkdir -p build/fpga/sim; cp sim/*.h build/fpga/sim/
python3 - $MHZ sim/g1r1_tb.cpp build/fpga/sim/g1r1_tb.cpp <<'P'
import sys
m, s = sys.argv[1], open(sys.argv[2]).read()
def sub(a, b):
    global s
    assert s.count(a) == 1, a; s = s.replace(a, b)
sub("const bool usb_edge = true;", "")
sub("top->clk = 0; top->usb_clk = usb_edge; top->eval();", "top->clk = 0; top->eval();")
sub("if (usb_edge) { usb.step(top->usb_oe, top->usb_dp_o, top->usb_dm_o); top->usb_dp_i = usb.dp(); top->usb_dm_i = usb.dm(); }",
    "static int ua = 0; for (ua += 48; ua >= %s; ua -= %s) { top->usb_clk = 1; top->eval(); usb.step(top->usb_oe, top->usb_dp_o, top->usb_dm_o); top->usb_dp_i = usb.dp(); top->usb_dm_i = usb.dm(); top->usb_clk = 0; top->eval(); }" % (m, m))
sub("top->clk = 1; top->usb_clk = 0; top->eval();", "top->clk = 1; top->eval();")
sub("usb.network(cyc * 125 / 6)", "usb.network(cyc * 1000 / %s)" % m)
open(sys.argv[3], "w").write(s)
P
CXX=$(command -v clang++ || echo g++)
verilator --cc --exe --build -j 4 -O3 --x-assign fast --x-initial fast --noassert -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK \
  --top-module g1r1_sim_top -GCHIP_MHZ=$MHZ --Mdir $O.obj -o ../$(basename $O) -CFLAGS -march=native -CFLAGS "$(pkg-config --cflags slirp)" -LDFLAGS "$(pkg-config --libs slirp)" \
  $([[ $CXX == *clang* ]] && echo --compiler clang) -MAKEFLAGS "CXX=$CXX LINK=$CXX OPT_FAST=-O3 OPT_SLOW=-O1" \
  build/cva6/verilator_config.vlt -f build/cva6.f $(make -s print-rtl) build/fpga/litedram_sim/gateware/litedram_sim.v \
  fpga/k7325t/g1r1_litedram.sv fpga/k7325t/sim/litedram_model.sv fpga/k7325t/sim/ddr_sim_top.sv "$PWD/build/fpga/sim/g1r1_tb.cpp" > $O.log 2>&1 || { grep -E 'rror' $O.log | head -30; exit 1; }
