#!/usr/bin/env bash
# layout/or.sh SCRIPT.tcl STAGE [NAME=VALUE ...]: runs one of the .tcl scripts here on a stage of
# the layout, for example: layout/or.sh timing.tcl 4_cts CORNER=slow
# CHIP=g1r1 for the core without pads, VARIANT=name for a separate run. Files go to $OUT (default /work/gc).
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=${WORK:-/work/orfs/out}; IHP_PDK=${IHP_PDK:-/work/pdk/ihp}; OUT=${OUT:-/work/gc}
R=$WORK/results/ihp-sg13g2/${CHIP:-g1chip}/${VARIANT:-base}; P=/OpenROAD-flow-scripts/flow/platforms/ihp-sg13g2
script=$1; stage=$2; shift 2; e=(); for v in "$@"; do e+=(-e "$v"); done
echo "database: $R/$stage.odb" >&2      # a wrong VARIANT once measured the chip without NPU2
docker run --rm -v "$WORK:$WORK:ro" -v "$IHP_PDK:$IHP_PDK:ro" -v "$OUT:$OUT" -v "$PWD/layout:/layout:ro" \
  -e IHP_PDK="$IHP_PDK" -e PLATFORM_DIR=$P -e ODB="$R/$stage.odb" -e SDC="$R/$stage.sdc" "${e[@]}" openroad/orfs \
  bash -c "source /OpenROAD-flow-scripts/env.sh > /dev/null 2>&1; openroad -exit /layout/$script"
