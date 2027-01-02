#!/usr/bin/env bash
# The SD card for the board, build/fpga/sw/sdcard.img: Aurora OS, signed, and a partition for /data.
# After make linux and software.sh. It goes on a whole SDHC or SDXC card, which erases what is on it.
set -euo pipefail
cd "$(dirname "$0")/../.."; O=build/fpga/sw; L=build/linux
scripts/mkstorage.sh build $O/sdcard.img > /dev/null        # for build/data.img; then the image with the board's device tree
python3 scripts/mkboot.py $O/sdcard.img 0x80000000:$L/fw_jump.bin 0x80200000:$L/Image 0x87000000:$O/board.dtb --root build/data.img
