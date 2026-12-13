#!/bin/bash
# Aurora-Nano-U sign-off after OpenROAD-flow-scripts has finished.
#   OUT = the flow's output folder holding results/, reports/, logs/
#         (copied out of the container), PDK = IHP-Open-PDK/ihp-sg13g2 checkout
#         with submodules, SRC = folder with constraint.sdc.
# Needs: docker image openroad/orfs:latest, klayout >= 0.30 on PATH, python3
# with klayout (the IHP run scripts use argparse only).
set -euo pipefail
OUT=${OUT:?}; PDK=${PDK:?}; SRC=${SRC:?}; ORFS_IMAGE=${ORFS_IMAGE:-openroad/orfs:latest}
HERE=$(cd "$(dirname "$0")" && pwd)
SIG=${SIG:-$PWD/signoff}; mkdir -p "$SIG"
GDS=$SIG/aurora_nano_u_chip.gds
cp "$OUT/results/ihp-sg13g2/aurora_nano_u/base/6_final.gds" "$SIG/aurora_nano_u_chip_nofill.gds"

# 0. metal and active fill: IHP's filler macros, then a tighter Metal1-5 pass
#    in the core so every 800 um window reaches the 25 % minimum density,
#    then extra GatPoly fill to reach the 15 % global minimum
klayout -b -r "$HERE/ihp_fill.drc" -rd in_gds="$SIG/aurora_nano_u_chip_nofill.gds" \
  -rd out_gds="$SIG/aurora_nano_u_chip_ihpfill.gds" -rd top=aurora_nano_u_chip > "$SIG/fill_ihp.log"
klayout -b -r "$HERE/tight_metal_fill.drc" -rd in_gds="$SIG/aurora_nano_u_chip_ihpfill.gds" \
  -rd out_gds="$SIG/aurora_nano_u_chip_mfill.gds" -rd top=aurora_nano_u_chip -rd core="351.36 351.54 1648.32 1648.08" > "$SIG/fill_tight.log"
klayout -b -r "$HERE/tight_gatpoly_fill.drc" -rd in_gds="$SIG/aurora_nano_u_chip_mfill.gds" \
  -rd out_gds="$GDS" -rd top=aurora_nano_u_chip > "$SIG/fill_gatpoly.log"

# 1. static timing, three corners, routed parasitics
docker run --rm -v "$OUT":/out -v "$SRC":/d -v "$HERE/sta_signoff.tcl":/sta.tcl "$ORFS_IMAGE" \
  bash -c 'source /OpenROAD-flow-scripts/env.sh >/dev/null; openroad -no_init -exit /sta.tcl' > "$SIG/sta_signoff.rpt"

# 2. CDL netlist of the routed design, then append IHP's cell netlists
cp "$HERE/bondpad.cdl" "$SIG/"
docker run --rm -v "$OUT":/out -v "$SIG":/sig -v "$HERE/write_cdl.tcl":/cdl.tcl "$ORFS_IMAGE" \
  bash -c 'source /OpenROAD-flow-scripts/env.sh >/dev/null; openroad -no_init -exit /cdl.tcl'
cat "$SIG/aurora_nano_u_chip.cdl" "$PDK/libs.ref/sg13g2_stdcell/cdl/sg13g2_stdcell.cdl" \
    "$PDK/libs.ref/sg13g2_io/cdl/sg13g2_io.cdl" "$SIG/bondpad.cdl" > "$SIG/aurora_nano_u_chip_lvs.cdl"

# 3. full DRC (all rule tables, density included) and LVS with IHP's KLayout decks
export KLAYOUT_PATH=$PDK/libs.tech/klayout KLAYOUT_HOME=$PDK/libs.tech/klayout
( cd "$PDK/libs.tech/klayout/tech/drc" && python3 run_drc.py --path="$GDS" --topcell=aurora_nano_u_chip \
    --run_dir="$SIG/drc" --mp=3 --run_mode=deep ) | tee "$SIG/drc_run.log"
# LVS, pass 1: extract the layout and compare with IHP's deck as shipped
( cd "$PDK/libs.tech/klayout/tech/lvs" && python3 run_lvs.py --layout="$GDS" \
    --netlist="$SIG/aurora_nano_u_chip_lvs.cdl" --topcell=aurora_nano_u_chip \
    --run_dir="$SIG/lvs" --run_mode=deep ) | tee "$SIG/lvs_run.log" || true
# LVS, pass 2: IHP's I/O cells as black boxes (see ../ihp-sg13g2/README.md),
# reusing the extracted layout netlist from pass 1
python3 "$HERE/lvs_blackbox_pads.py" "$SIG/lvs/aurora_nano_u_chip_extracted.cir" "$SIG/aurora_nano_u_chip.cdl" \
    "$PDK/libs.ref/sg13g2_stdcell/cdl/sg13g2_stdcell.cdl" "$PDK/libs.ref/sg13g2_io/cdl/sg13g2_io.cdl" \
    "$SIG/bondpad.cdl" > "$SIG/aurora_nano_u_chip_lvs_bb.cdl"
BB=$PDK/libs.tech/klayout/tech/lvs_bb      # must sit next to lvs/: run_lvs.py finds versions.txt by path
rm -rf "$BB" && cp -r "$PDK/libs.tech/klayout/tech/lvs" "$BB"
( cd "$BB" && patch -p1 sg13g2.lvs < "$HERE/sg13g2_lvs_blackbox_pads.patch" && \
  python3 run_lvs.py --layout="$GDS" --layout_netlist="$SIG/lvs/aurora_nano_u_chip_extracted.cir" \
    --netlist="$SIG/aurora_nano_u_chip_lvs_bb.cdl" --topcell=aurora_nano_u_chip \
    --run_dir="$SIG/lvs_bb" --run_mode=deep ) | tee "$SIG/lvs_bb_run.log"
