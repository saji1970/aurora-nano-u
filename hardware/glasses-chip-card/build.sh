#!/bin/sh
# Place the card, route it, check it with KiCad. About 2 minutes. ORDER=near or mixed (circuit.py), SEED=1, 2, ...
set -e
D=../glasses-main-board
mkdir -p route
$D/run.sh python3 $D/place.py
$D/run.sh python3 $D/route.py pads
g++ -O3 -std=c++17 -o route/weave $D/weave.cpp
./route/weave "${SEED:-1}" 200
$D/run.sh python3 $D/route.py finish
$D/run.sh kicad-cli pcb drc --severity-all --format json -o drc.json aurora-chip-card.kicad_pcb
python3 check.py
