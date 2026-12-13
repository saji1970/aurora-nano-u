#!/bin/bash
# Rebuild TPU4572 (Aurora-Nano-U) from RTL and repeat every sign-off step.
#
#   ./reproduce.sh            (work folder: ./tpu4572_build, or set WORK=...)
#
# Needs: docker, git, python3, KLayout >= 0.30 on PATH with its Python module
# (pip install klayout), about 20 GB of disk and 16 GB of RAM. Runtime on 4 cores:
# about 1.5 h place and route, 30 min fill, 80 min DRC, 30 min LVS.
#
# Pinned versions: OpenROAD-flow-scripts image digest below (OpenROAD 26Q4-2853),
# IHP-Open-PDK commit below (DRC/LVS decks, filler macros, seal-ring PCell).
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
M=$HERE/TPU4572-main
WORK=${WORK:-$PWD/tpu4572_build}
ORFS_IMAGE=${ORFS_IMAGE:-openroad/orfs@sha256:f9aecc32b6c4557b4744998ac249704057c9962327a0437b569736573cb001a3}
PDK_COMMIT=e73adb4045731ddec21634146d536380057f6a26
F=/OpenROAD-flow-scripts/flow
mkdir -p "$WORK"; WORK=$(cd "$WORK" && pwd)

echo "== 1. IHP-Open-PDK at $PDK_COMMIT"
[ -d "$WORK/IHP-Open-PDK/.git" ] || git clone https://github.com/IHP-GmbH/IHP-Open-PDK "$WORK/IHP-Open-PDK"
git -C "$WORK/IHP-Open-PDK" checkout -q "$PDK_COMMIT"
git -C "$WORK/IHP-Open-PDK" submodule update --init --recursive -q

echo "== 2. synthesis, place and route (OpenROAD-flow-scripts)"
D=$WORK/design; mkdir -p "$D/rtl" "$WORK"/flow/{logs,reports,results,objects}
cp "$M"/rtl/*.v "$D/rtl/"; cp "$M"/Flow/scripts/ORFS/* "$D/"; cp "$M/constraints/sdc/constraint.sdc" "$D/"
docker run --rm -v "$D":$F/designs/ihp-sg13g2/aurora_nano_u \
  -v "$WORK/flow/logs":$F/logs -v "$WORK/flow/reports":$F/reports \
  -v "$WORK/flow/results":$F/results -v "$WORK/flow/objects":$F/objects \
  "$ORFS_IMAGE" bash -c "cd /OpenROAD-flow-scripts && source env.sh >/dev/null && cd flow && \
  make DESIGN_CONFIG=./designs/ihp-sg13g2/aurora_nano_u/config.mk FLOW_VARIANT=base NUM_CORES=\$(nproc)"

echo "== 3. fill, STA, DRC, LVS"
OUT="$WORK/flow" PDK="$WORK/IHP-Open-PDK/ihp-sg13g2" SRC="$D" SIG="$WORK/signoff" ORFS_IMAGE="$ORFS_IMAGE" \
  bash "$M/Flow/scripts/signoff/signoff.sh"

echo "== 4. release GDS with top cell TPU4572"
python3 "$M/Flow/scripts/signoff/rename_top.py" "$WORK/signoff/aurora_nano_u_chip.gds" "$WORK/TPU4572.gds" TPU4572
echo "built:    $(md5sum < "$WORK/TPU4572.gds" | cut -d' ' -f1)"
echo "released: $(cut -d' ' -f1 "$HERE/release/v.1.0.0/gds/TPU4572.gds.md5")"
echo "Reports: $WORK/signoff (sta_signoff.rpt, drc/, lvs_bb/). Compare the GDS with KLayout XOR if the checksums differ."
