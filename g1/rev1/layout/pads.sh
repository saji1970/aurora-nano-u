#!/usr/bin/env bash
# IHP's open pads at 1.8 V: transistor-level simulation, about 5 minutes.
set -euo pipefail
cd "$(dirname "$0")/.."; O="$PWD/build/pads"; mkdir -p "$O"; chmod 777 "$O"
docker run --rm --entrypoint bash -v "$PWD/layout:/w:ro" -v "$O:/out" hpretl/iic-osic-tools -lc \
  'cp /foss/pdks/ihp-sg13g2/libs.tech/ngspice/.spiceinit /tmp/; export HOME=/tmp PDK_ROOT=/foss/pdks PDK=ihp-sg13g2; python3 /w/pads.py > /out/pads.csv'
cp "$O/pads.csv" layout/pads.csv
cat layout/pads.csv
