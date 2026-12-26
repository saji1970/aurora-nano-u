#!/usr/bin/env bash
# or.sh timing.tcl STAGE CORNER=slow [WIRES=none] : runs a script on a stage of the layout
set -euo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-/work/orfs-boom}; IHP_PDK=${IHP_PDK:-/work/pdk/ihp}; R=$OUT/results/ihp-sg13g2/boomtile/base
script=$1; stage=$2; shift 2; e=(-e WIRES=placed); for v in "$@"; do e+=(-e "$v"); done
docker run --rm -v "$OUT:$OUT:ro" -v "$IHP_PDK:$IHP_PDK:ro" -v "$PWD:/layout:ro" -e IHP_PDK="$IHP_PDK" -e PLATFORM_DIR=/OpenROAD-flow-scripts/flow/platforms/ihp-sg13g2 \
  -e ODB="$R/$stage.odb" -e SDC="$R/$stage.sdc" "${e[@]}" openroad/orfs bash -c "source /OpenROAD-flow-scripts/env.sh > /dev/null 2>&1; openroad -exit /layout/$script"
