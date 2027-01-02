#!/usr/bin/env bash
# layout/run.sh [STAGE]: layout of the whole chip with the OpenROAD flow scripts in Docker;
# CONFIG=config for the core area alone, without pads.
# STAGE is synth, floorplan, place, cts, route or finish (default). Results in $WORK.
# Needs about 16 GB of memory, 20 GB of disk and most of a day on 4 cores.
set -euo pipefail
cd "$(dirname "$0")/.."
# PLACES=file, from layout/places.tcl after a first placement: the scan chains follow the positions.
# VARIANT=name keeps the results of a run apart from the others.
CONFIG=${CONFIG:-chip}; WORK=${WORK:-/work/orfs/out}; IHP_PDK=${IHP_PDK:-/work/pdk/ihp}; CVA6=$(readlink -f build/cva6)
[ -d "$IHP_PDK" ] || git clone --depth 1 https://github.com/IHP-GmbH/IHP-Open-PDK "$IHP_PDK"
make -s build/layout/rtl.txt
if [ ! -f build/layout/aurora_keybit.gds ] || [ layout/keybit.py -nt build/layout/aurora_keybit.gds ]; then      # our own cell, from the flow's copy of IHP's
  P=$(mktemp -d); docker run --rm -v "$P:/o" openroad/orfs bash -c 'cp -r /OpenROAD-flow-scripts/flow/platforms/ihp-sg13g2/{gds,lef,lib} /o/ && chmod -R a+rwX /o'
  python3 layout/keybit.py "$P" "$P/out"
  for f in "$P"/out/*; do cmp -s "$f" "build/layout/${f##*/}" || cp "$f" build/layout/; done; touch build/layout/aurora_keybit.gds; rm -rf "$P"      # an unchanged file starts no new run
fi
sed "s|^export REV1 .*|export REV1 = $PWD|" layout/config.mk > build/layout/config.mk
cp layout/chip.mk build/layout/chip.mk
mkdir -p "$WORK"; TOP=$(git rev-parse --show-toplevel)
# The fine wiring saves itself after every round, 1 GB each (layout/snapshots.tcl): keep the newest two, the older one is surely complete.
( while sleep 10; do ls -t "$WORK"/results/*/*/"${VARIANT:-base}"/snap/*.odb 2> /dev/null | tail -n +3 | xargs -r rm -f || true; done ) & trap "kill $!" EXIT
docker run --rm --name aurora-layout${VARIANT:+-$VARIANT} -v "$TOP:$TOP:ro" -v "$WORK:$WORK" -v "$IHP_PDK:$IHP_PDK:ro" -v "$CVA6:$CVA6:ro" \
  ${PLACES:+-v "$PLACES:$PLACES:ro" -e SCAN_PLACES="$PLACES"} -w /OpenROAD-flow-scripts/flow openroad/orfs bash -c \
  "source ../env.sh > /dev/null 2>&1; make ${MAKEARGS:-} REV1=$PWD DESIGN_CONFIG=$PWD/build/layout/$CONFIG.mk WORK_HOME=$WORK IHP_PDK=$IHP_PDK ${VARIANT:+FLOW_VARIANT=$VARIANT} NUM_CORES=$(nproc) ${1:-finish}"
