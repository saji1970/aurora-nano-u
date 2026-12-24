#!/usr/bin/env bash
# SD card for the simulated board: boot table with OpenSBI, Linux and the device
# tree, and an empty 16 MB ext4 partition for /data. Usage: mksd.sh BUILD_DIR OUT
set -euo pipefail
B="$1"; OUT="$2"; HERE="$(cd "$(dirname "$0")" && pwd)"
FS="$(mktemp)"; trap 'rm -f "$FS"' EXIT
truncate -s 16M "$FS"
mke2fs -q -t ext4 -L aurora-data -E root_owner=0:0 "$FS"
python3 "$HERE/mkboot.py" "$OUT" 0x80000000:"$B/linux/fw_jump.bin" 0x80200000:"$B/linux/Image" \
  0x87000000:"$B/linux/aurora-g1r1.dtb" --root "$FS"
