#!/usr/bin/env bash
# layout/run.sh [STAGE]: trial layout with the OpenROAD flow scripts in Docker.
# STAGE is synth, floorplan, place, cts, route or finish (default). Results in $WORK.
# Needs about 16 GB of memory, 20 GB of disk and most of a day on 4 cores.
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=${WORK:-/work/orfs/out}; IHP_PDK=${IHP_PDK:-/work/pdk/ihp}; CVA6=$(readlink -f build/cva6)
[ -d "$IHP_PDK" ] || git clone --depth 1 https://github.com/IHP-GmbH/IHP-Open-PDK "$IHP_PDK"
make -s build/layout/rtl.txt
sed "s|^export REV1 .*|export REV1 = $PWD|" layout/config.mk > build/layout/config.mk
mkdir -p "$WORK"; TOP=$(git rev-parse --show-toplevel)
docker run --rm --name aurora-layout -v "$TOP:$TOP:ro" -v "$WORK:$WORK" -v "$IHP_PDK:$IHP_PDK:ro" -v "$CVA6:$CVA6:ro" \
  -w /OpenROAD-flow-scripts/flow openroad/orfs bash -c \
  "source ../env.sh > /dev/null 2>&1; make DESIGN_CONFIG=$PWD/build/layout/config.mk WORK_HOME=$WORK IHP_PDK=$IHP_PDK NUM_CORES=$(nproc) ${1:-finish}"
