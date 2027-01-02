#!/usr/bin/env bash
# layout7/or.sh SCRIPT.tcl ODB [NAME=VALUE ...]: runs an OpenROAD script on a stage of the 7 nm layout,
# e.g. layout7/or.sh layout7/picture.tcl 2_floorplan OUT=/work/orfs7/a.png
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=${WORK:-/work/orfs7}; RES=$WORK/results/asap7/g1r1_7nm/${VARIANT:-base}; TOP=$(git rev-parse --show-toplevel); S=$1; ODB=$RES/$2.odb; shift 2
docker run --rm -v "$TOP:$TOP:ro" -v "$WORK:$WORK" -v /work/gates7:/work/gates7 -w "$PWD" -e REV1="$PWD" -e RES="$RES" -e ODB="$ODB" -e QT_QPA_PLATFORM=offscreen \
  -e P=/OpenROAD-flow-scripts/flow/platforms/asap7 ${1:+$(printf -- '-e %s ' "$@")} "${IMAGE:-openroad/orfs}" bash -c "source /OpenROAD-flow-scripts/env.sh > /dev/null 2>&1; openroad -exit ${GUI:+-gui} $S"
