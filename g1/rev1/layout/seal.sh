#!/usr/bin/env bash
# layout/seal.sh IN.gds OUT.gds: puts IHP's seal ring (its own generator) around the chip, 45 um
# from the pads to the cutting edge: it keeps cracks and moisture out when the wafer is sawn
set -euo pipefail
G=$(readlink -f "$1"); T=$(mktemp -d); chmod 777 "$T"
read -r W H < <(python3 -c "
import klayout.db as d,sys
l=d.Layout(); l.read(sys.argv[1]); b=max(l.top_cells(),key=lambda c:c.bbox().area()).dbbox(); print(b.width()+90,b.height()+90)" "$G")
docker run --rm --entrypoint bash -v "$T:/o" hpretl/iic-osic-tools -lc "
  export PDK_ROOT=/foss/pdks PDK=ihp-sg13g2 KLAYOUT_PATH=/foss/pdks/ihp-sg13g2/libs.tech/klayout; cd /tmp
  klayout -n sg13g2 -zz -r \$KLAYOUT_PATH/tech/scripts/sealring.py -rd length=$W -rd width=$H -rd output=/o/ring.gds" > "$T/log" 2>&1
python3 - "$G" "$T/ring.gds" "$2" <<'E2'
import klayout.db as d, sys
chip, ring = d.Layout(), d.Layout(); chip.read(sys.argv[1]); ring.read(sys.argv[2])
top = max(chip.top_cells(), key=lambda c: c.bbox().area()); b = top.dbbox(); r = ring.top_cell().dbbox()
assert abs(r.width() - b.width() - 90) < .01 and abs(r.height() - b.height() - 90) < .01, (r, b)
seal = chip.create_cell('sealring'); seal.copy_tree(ring.top_cell())
top.insert(d.DCellInstArray(seal.cell_index(), d.DTrans(b.left - 45 - r.left, b.bottom - 45 - r.bottom)))
chip.write(sys.argv[3]); print('chip with seal ring:', top.dbbox())
E2
rm -rf "$T"
