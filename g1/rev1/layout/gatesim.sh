#!/usr/bin/env bash
# layout/gatesim.sh: runs the hardware self test on the gates that synthesis made (after
# "layout/run.sh synth"), with every cell's function from IHP's library file. The four
# parts of the test run side by side at about 1,300 clocks per second: about an hour.
# Also writes how busy each flip-flop was, for layout/power.tcl.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=${WORK:-/work/orfs/out}; IHP_PDK=${IHP_PDK:-/work/pdk/ihp}; O=${GATES:-/work/gates}; PARTS=${PARTS:-1 2 4 8}
DESIGN=${DESIGN:-g1chip}     # or g1r1, the design without its pads
TOP=$([ $DESIGN = g1chip ] && echo "rtl/g1r1_uart_line.sv sim/g1r1_chip_top.sv" || echo sim/g1r1_sim_top.sv)
ODB=$WORK/results/ihp-sg13g2/$DESIGN/${VARIANT:-base}/1_synth.odb; R=$PWD/build; M=$IHP_PDK/ihp-sg13g2/libs.ref/sg13g2_sram/verilog
mkdir -p "$O"
docker run --rm -v "$WORK:$WORK:ro" -v "$O:/out" -v "$PWD/layout:/layout:ro" -e ODB="$ODB" -e OUT=/out/gates.txt openroad/orfs bash -c '
  source /OpenROAD-flow-scripts/env.sh > /dev/null 2>&1
  cp /OpenROAD-flow-scripts/flow/platforms/ihp-sg13g2/lib/sg13g2_stdcell_typ_1p20V_25C.lib /out/
  openroad -exit /layout/netlist.tcl' > "$O/netlist.log"
python3 layout/gates.py "$O/sg13g2_stdcell_typ_1p20V_25C.lib" "$O/gates.txt" "$O/gates.names" > "$O/gates.v"
verilator --cc --exe --build -j 3 -O3 --no-timing --x-assign fast --x-initial fast --noassert \
  -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK -Wno-MULTIDRIVEN --output-split 20000 --output-split-cfuncs 2000 \
  --top-module g1r1_sim_top --Mdir "$O/obj" -o "$O/gatesim" -CFLAGS -march=native -DFUNCTIONAL -DACTIVITY -DGATES \
  -CFLAGS "$(pkg-config --cflags slirp)" -LDFLAGS "$(pkg-config --libs slirp)" -MAKEFLAGS "OPT_FAST=-O1 OPT_SLOW=-O0" \
  "$O/gates.v" "$M"/RM_IHPSG13_*_bm_bist.v "$M/RM_IHPSG13_1P_core_behavioral_bm_bist.v" "$M/RM_IHPSG13_2P_core_behavioral_bm_bist_ideal.v" \
  $TOP sim/g1r1_mem_dpi.sv "$PWD/sim/g1r1_tb.cpp" > "$O/build.log" 2>&1
make -s $(for p in $PARTS; do echo "build/tests-$p.sig"; done)
for p in $PARTS; do
  mkdir -p "$O/run-$p"
  (cd "$O/run-$p" && "$O/gatesim" --strap 2 --load 0x80000000 "$R/tests-$p.bin" --load 0x87FFE000 "$R/tests-$p.sig" --emmc-blank 1024 --ppm test- \
     --max-cycles 60000000 "+activity=$O/activity-$p" > out.txt 2>&1) &
done
wait || true
grep -H "FAIL\|RESULT\|^checks" "$O"/run-*/out.txt
[ "$(cat "$O"/run-*/out.txt | grep -c "RESULT: PASS")" = "$(wc -w <<< "$PARTS")" ]
