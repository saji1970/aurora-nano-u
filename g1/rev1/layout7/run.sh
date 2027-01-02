#!/usr/bin/env bash
# layout7/run.sh [STAGE]: the core of the chip in ASAP7 (7 nm, research only), with the OpenROAD flow scripts
# in Docker. STAGE is synth, floorplan, place, cts, route or finish (default). Results in $WORK.
# PERIOD=ps changes the clock, VARIANT=name keeps the results of a run apart.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=${WORK:-/work/orfs7}; IMAGE=${IMAGE:-openroad/orfs}; CVA6=$(readlink -f build/cva6); TOP=$(git rev-parse --show-toplevel)
[ -f build/layout/rtl.txt ] || make -s build/layout/rtl.txt
make -s build/layout7/sram7.v build/layout7/cva6.f
mkdir -p "$WORK"
docker run --rm --name "aurora-7nm${VARIANT:+-$VARIANT}" -v "$TOP:$TOP:ro" -v "$WORK:$WORK" -v "$CVA6:$CVA6:ro" \
  ${PERIOD:+-e PERIOD="$PERIOD"} -w /OpenROAD-flow-scripts/flow "$IMAGE" bash -c \
  "source ../env.sh > /dev/null 2>&1; make ${MAKEARGS:-} REV1=$PWD DESIGN_CONFIG=$PWD/layout7/config.mk WORK_HOME=$WORK ${VARIANT:+FLOW_VARIANT=$VARIANT} NUM_CORES=$(nproc) ${1:-finish}"
