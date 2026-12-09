#!/bin/bash
# Aurora-Nano-U sign-off after OpenROAD-flow-scripts has finished.
#   OUT = the flow's output folder holding results/, reports/, logs/
#         (copied out of the container), PDK = IHP-Open-PDK/ihp-sg13g2 checkout
#         with submodules, SRC = folder with constraint.sdc.
# Needs: docker image openroad/orfs:latest, klayout >= 0.30 on PATH, python3
# with klayout (the IHP run scripts use argparse only).
set -euo pipefail
OUT=${OUT:?}; PDK=${PDK:?}; SRC=${SRC:?}
HERE=$(cd "$(dirname "$0")" && pwd)
SIG=${SIG:-$PWD/signoff}; mkdir -p "$SIG"
GDS=$SIG/aurora_nano_u_chip.gds
cp "$OUT/results/ihp-sg13g2/aurora_nano_u/base/6_final.gds" "$GDS"

# 1. static timing, three corners, routed parasitics
docker run --rm -v "$OUT":/out -v "$SRC":/d -v "$HERE/sta_signoff.tcl":/sta.tcl openroad/orfs:latest \
  bash -c 'source /OpenROAD-flow-scripts/env.sh >/dev/null; openroad -no_init -exit /sta.tcl' > "$SIG/sta_signoff.rpt"

# 2. CDL netlist of the routed design, then append IHP's cell netlists
cp "$HERE/bondpad.cdl" "$SIG/"
docker run --rm -v "$OUT":/out -v "$SIG":/sig -v "$HERE/write_cdl.tcl":/cdl.tcl openroad/orfs:latest \
  bash -c 'source /OpenROAD-flow-scripts/env.sh >/dev/null; openroad -no_init -exit /cdl.tcl'
cat "$SIG/aurora_nano_u_chip.cdl" "$PDK/libs.ref/sg13g2_stdcell/cdl/sg13g2_stdcell.cdl" \
    "$PDK/libs.ref/sg13g2_io/cdl/sg13g2_io.cdl" "$SIG/bondpad.cdl" > "$SIG/aurora_nano_u_chip_lvs.cdl"

# 3. full DRC (all rule tables, density included) and LVS with IHP's KLayout decks
export KLAYOUT_PATH=$PDK/libs.tech/klayout KLAYOUT_HOME=$PDK/libs.tech/klayout
( cd "$PDK/libs.tech/klayout/tech/drc" && python3 run_drc.py --path="$GDS" --topcell=aurora_nano_u_chip \
    --run_dir="$SIG/drc" --mp=3 --run_mode=deep ) | tee "$SIG/drc_run.log"
( cd "$PDK/libs.tech/klayout/tech/lvs" && python3 run_lvs.py --layout="$GDS" \
    --netlist="$SIG/aurora_nano_u_chip_lvs.cdl" --topcell=aurora_nano_u_chip \
    --run_dir="$SIG/lvs" --run_mode=deep ) | tee "$SIG/lvs_run.log"
