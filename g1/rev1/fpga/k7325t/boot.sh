#!/usr/bin/env bash
# Aurora OS on the simulated board at its own clock: start, status, scanner check, power off. About 1.5 hours.
# After make linux, software.sh and sim.sh. The report is build/fpga/sw/boot.log, the screens board-*.ppm there.
set -euo pipefail
cd "$(dirname "$0")/../.."; R=$PWD; O=$R/build/fpga/sw; L=$R/build/linux
scripts/mkstorage.sh build $O/emmc.img; printf 'status\n' > $O/s.txt; printf 'power off\nyes\n' > $O/e.txt
python3 scripts/mkboot.py --header $O/linux.sig 0x80000000:$L/fw_jump.bin 0x80200000:$L/Image 0x87000000:$O/board.dtb
cd $O; $R/build/g1r1sim-ddr --strap 2 --load 0x87FFE000 linux.sig --load 0x80000000 $L/fw_jump.bin --load 0x80200000 $L/Image --load 0x87000000 board.dtb \
  --emmc emmc.img --ppm board- --max-cycles 1000000000 --script "aurora> " s.txt \
  --send-after "aurora> " shell --send-after "# " scanner-check --send-after "# " exit --script "aurora> " e.txt > boot.log
grep -a "scanner picture: 0 of" boot.log && grep -a "fb0: 640x400" boot.log && grep -a Goodbye boot.log
