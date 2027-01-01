#!/usr/bin/env bash
# Place and route for the 325T with openXC7's nextpnr, then the bitstream: build/fpga/seed<seed>.bit.
#   fpga/k7325t/route.sh [seed]
set -euo pipefail
cd "$(dirname "$0")/../.."; T=${T:-/work}; O=build/fpga; S=${1:-1}; N=$O/seed$S; PART=xc7k325tffg676-2; P1=xc7k325tffg676-1   # the database has one directory for all speed grades
$T/nextpnr/build/nextpnr-himbaechel --device $PART --chipdb $T/chipdb/xc7k325t.bin --json $O/top.json -o xdc=fpga/k7325t/pins.xdc -o fasm=$N.fasm \
  --seed $S --timing-allow-fail --threads 4 --report $N.json -l $N.log -q ${PNR:-}
DB=$T/prjxray-db/kintex7
PYTHONPATH=$T/prjxray $T/venv/bin/python -W ignore fpga/k7325t/fasm2frames.py $T/prjxray/utils/fasm2frames.py --part $P1 --db-root $DB $N.fasm > $N.frames
$T/prjxray/build/tools/xc7frames2bit --part_file $DB/$P1/part.yaml --part_name $PART --frm_file $N.frames --output_file $N.bit
ls -la $N.bit
