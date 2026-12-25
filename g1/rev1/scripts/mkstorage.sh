#!/usr/bin/env bash
# Image of the built-in storage with Aurora OS installed: boot table with the
# start-up picture, OpenSBI, Linux and the device tree, then a 16 MB ext4
# partition for /data. The same image on an SD card starts the board too.
# Usage: mkstorage.sh BUILD_DIR OUT [COMMAND_CENTRE_ADDRESS PORT]
set -euo pipefail
B="$1"; OUT="$2"; HERE="$(cd "$(dirname "$0")" && pwd)"
D="$B/data-files"; FS="$B/data.img"
mkdir -p "$D/photos"
echo "${3:-10.0.2.2} ${4:-8080}" > "$D/command-centre.txt"
dd if=/dev/zero of="$FS" bs=1M count=16 status=none
mke2fs -q -F -t ext4 -L aurora-data -E root_owner=0:0 -d "$D" "$FS"
python3 "$HERE/../sw/os/mksplash.py" "$B/splash.bin"
python3 "$HERE/mkboot.py" "$OUT" 0x87F00000:"$B/splash.bin" 0x80000000:"$B/linux/fw_jump.bin" 0x80200000:"$B/linux/Image" \
  0x87000000:"$B/linux/aurora-g1r1.dtb" --entry 0x80000000 --root "$FS"
