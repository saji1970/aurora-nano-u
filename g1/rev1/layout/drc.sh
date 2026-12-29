#!/usr/bin/env bash
# layout/drc.sh GDS OUTDIR [OPTIONS of IHP's run_drc.py]: IHP's layout rules in KLayout,
# for the top cell g1r1_chip
set -euo pipefail
G=$(readlink -f "$1"); O=$(readlink -f "$2"); shift 2; chmod 777 "$O"     # the program runs as another user
docker run --rm --entrypoint bash -v "$(dirname "$G"):$(dirname "$G"):ro" -v "$O:$O" hpretl/iic-osic-tools -lc "
  export PATH=\$PATH:/foss/tools/klayout:/foss/tools/bin; cd /foss/pdks/ihp-sg13g2/libs.tech/klayout/tech/drc
  python3 run_drc.py --path=$G --topcell=g1r1_chip --run_dir=$O $*" | grep -a "violat\|Total\|rror"
