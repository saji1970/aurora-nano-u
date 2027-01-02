#!/usr/bin/env bash
# layout7/gatesim.sh: the hardware self test on the 7 nm gates that synthesis made (after "layout7/run.sh synth").
# The four parts run side by side. Also counts how busy the chip is, for layout7/report.tcl.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=${WORK:-/work/orfs7}; O=${GATES:-/work/gates7}; PARTS=${PARTS:-1 2 4 8}; IMAGE=${IMAGE:-openroad/orfs}; R=$PWD/build
mkdir -p "$O/lib"
docker run --rm -v "$WORK:$WORK:ro" -v "$O:/out" -v "$PWD/layout:/layout:ro" -e ODB="$WORK/results/asap7/g1r1_7nm/${VARIANT:-base}/1_synth.odb" -e OUT=/out/gates.txt "$IMAGE" bash -c '
  source /OpenROAD-flow-scripts/env.sh > /dev/null 2>&1
  cp /OpenROAD-flow-scripts/flow/platforms/asap7/lib/NLDM/asap7sc7p5t_*_RVT_TT_nldm_2* /out/lib/
  openroad -exit /layout/netlist.tcl' > "$O/netlist.log"
python3 layout7/gates7.py "$O/lib" "$O/gates.txt" "$O/gates.names" > "$O/gates.v"
verilator --cc --exe --build -j 3 -O3 --no-timing --x-assign fast --x-initial fast --noassert \
  -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK -Wno-MULTIDRIVEN --output-split 20000 --output-split-cfuncs 2000 \
  --top-module g1r1_sim_top --Mdir "$O/obj" -o "$O/gatesim" -CFLAGS -march=native \
  -CFLAGS "$(pkg-config --cflags slirp)" -LDFLAGS "$(pkg-config --libs slirp)" -MAKEFLAGS "OPT_FAST=-O2 OPT_SLOW=-O0" \
  "$O/gates.v" build/layout7/sram7.v sim/g1r1_mem_dpi.sv sim/g1r1_sim_top.sv "$PWD/sim/g1r1_tb.cpp" > "$O/build.log" 2>&1
make -s $(for p in $PARTS; do echo "build/tests-$p.bin build/tests-$p.sig"; done)
for p in $PARTS; do
  mkdir -p "$O/run-$p"
  (cd "$O/run-$p" && "$O/gatesim" --strap 2 --load 0x80000000 "$R/tests-$p.bin" --load 0x87FFE000 "$R/tests-$p.sig" --emmc-blank 1024 --ppm test- \
     --max-cycles 60000000 "+activity=$O/activity-$p" > out.txt 2>&1) &
done
wait || true
grep -H "FAIL\|RESULT\|^checks" "$O"/run-*/out.txt
[ "$(cat "$O"/run-*/out.txt | grep -c "RESULT: PASS")" = "$(wc -w <<< "$PARTS")" ]
