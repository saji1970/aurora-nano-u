#!/usr/bin/env bash
# layout/scan.sh: the tests after manufacture, tried on the gates (after "layout/run.sh synth").
# How many faults does the scan test find? Then a tester program (sim/scan_tb.cpp) runs the
# memory self test and some of the scan patterns on the simulated gates, and once more with a dead
# cell in one memory. VARIANT as for run.sh, PATTERNS = "random aimed", how many patterns of each kind.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=${WORK:-/work/orfs/out}; IHP_PDK=${IHP_PDK:-/work/pdk/ihp}; O=${GATES:-/work/scan}
ODB=$WORK/results/ihp-sg13g2/g1chip/${VARIANT:-base}/1_synth.odb; M=$IHP_PDK/ihp-sg13g2/libs.ref/sg13g2_sram/verilog
mkdir -p "$O"
docker run --rm -v "$WORK:$WORK:ro" -v "$O:/out" -v "$PWD/layout:/layout:ro" -e ODB="$ODB" -e OUT=/out/gates.txt openroad/orfs bash -c '
  source /OpenROAD-flow-scripts/env.sh > /dev/null 2>&1
  cp /OpenROAD-flow-scripts/flow/platforms/ihp-sg13g2/lib/sg13g2_stdcell_typ_1p20V_25C.lib /out/
  openroad -exit /layout/netlist.tcl' > "$O/netlist.log"
LIB=$O/sg13g2_stdcell_typ_1p20V_25C.lib
python3 layout/scan_model.py "$O/gates.txt" "$LIB" "$O/model.txt"
clang++ -O3 -march=native -pthread -o "$O/scan_faults" layout/scan_faults.cpp
(cd "$O" && exec ./scan_faults model.txt ${PATTERNS:-1024 16384} vectors.txt "${VECTORS:-12}" > faults.log) & FAULTS=$!     # beside the build below
python3 layout/gates.py "$LIB" "$O/gates.txt" "$O/gates.names" > "$O/gates.v"
# IHP's memory model, with a cell that is always 0 in memory number +break=N
python3 - "$M/RM_IHPSG13_1P_core_behavioral_bm_bist.v" "$O/ram_1p.v" <<'P'
import sys
s = open(sys.argv[1]).read(); a = "dr_r<=memory[ADDR_MUX];"
assert s.count(a) == 1
s = s.replace(a, "dr_r<=memory[ADDR_MUX] & ~{{(P_DATA_WIDTH-3){1'b0}}, broken && ADDR_MUX == 7, 2'b0};")
s = s.replace("module SRAM_1P", "int ram_number = 0;\nmodule SRAM_1P").replace("reg [P_DATA_WIDTH-1:0]    dr_r;",
  "reg [P_DATA_WIDTH-1:0]    dr_r;\nbit broken = 0; int me, which;\ninitial begin me = ram_number; ram_number = ram_number + 1; if ($value$plusargs(\"break=%d\", which)) broken = which == me; end")
open(sys.argv[2], "w").write(s)
P
verilator --cc --exe --build -j 2 -O3 --no-timing --x-assign fast --x-initial fast --noassert \
  -Wno-fatal -Wno-lint -Wno-style -Wno-UNOPTFLAT -Wno-BLKANDNBLK -Wno-MULTIDRIVEN --output-split 20000 --output-split-cfuncs 2000 \
  --top-module scan_top --Mdir "$O/obj" -o "$O/scan_tb" -CFLAGS -march=native -DFUNCTIONAL -DGATES -MAKEFLAGS "OPT_FAST=-O1 OPT_SLOW=-O0" \
  "$O/gates.v" $(ls "$M"/RM_IHPSG13_*_bm_bist.v | grep -v 1P_core) "$O/ram_1p.v" "$M/RM_IHPSG13_2P_core_behavioral_bm_bist_ideal.v" \
  sim/scan_top.sv "$PWD/sim/scan_tb.cpp" > "$O/build.log" 2>&1
wait $FAULTS; cat "$O/faults.log"; L=$(sed -n 2p "$O/model.txt")
(BROKEN=1 "$O/scan_tb" none +break=17 > "$O/broken.log" 2>&1 &); "$O/scan_tb" "$O/vectors.txt" $L | tee "$O/good.log"
while pgrep -f "$O/scan_tb none" > /dev/null; do sleep 1; done
cat "$O/broken.log"; grep -q "RESULT: PASS" "$O/good.log" && grep -q "RESULT: PASS" "$O/broken.log"
