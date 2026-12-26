#!/usr/bin/env bash
# run.sh STAGE : trial layout of BoomTile with the OpenROAD flow scripts (synth, floorplan, place, cts).
# GEN = Chipyard's generated Verilog of a chip with medium BOOM, OUT = results.
set -euo pipefail
cd "$(dirname "$0")"; HERE=$PWD; OUT=${OUT:-/work/orfs-boom}; IHP_PDK=${IHP_PDK:-/work/pdk/ihp}
GEN=${GEN:-/work/chipyard/sims/verilator/generated-src/chipyard.harness.TestHarness.AuroraBoomNoL2Config/gen-collateral}
mkdir -p "$OUT"; python3 mems.py > "$OUT/new"
# leave unchanged files alone, or everything is made again
keep() { cmp -s "$OUT/new" "$1" || cp "$OUT/new" "$1"; }; keep "$OUT/mems.sv"
(cd "$GEN" && ls *.sv *.v) | grep -vE '\.mems\.v$|^TestDriver|TestHarness|^Sim|^plusarg|^spike' | sed "s|^|$GEN/|" > "$OUT/new"
echo "$OUT/mems.sv" >> "$OUT/new"; keep "$OUT/rtl.txt"
docker run --rm --name boom-layout -v "$HERE:$HERE:ro" -v "$GEN:$GEN:ro" -v "$OUT:$OUT" -v "$IHP_PDK:$IHP_PDK:ro" -w /OpenROAD-flow-scripts/flow openroad/orfs \
  bash -c "source ../env.sh > /dev/null 2>&1; make HERE=$HERE OUT=$OUT IHP_PDK=$IHP_PDK DESIGN_CONFIG=$HERE/config.mk WORK_HOME=$OUT NUM_CORES=$(nproc) ${1:-cts}"
