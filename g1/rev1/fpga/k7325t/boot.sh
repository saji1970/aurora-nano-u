#!/usr/bin/env bash
# Aurora OS on the simulated board at its own clock, with only the SD card as storage, as on the real board.
# After make linux, software.sh, sdcard.sh and sim.sh. Reports and screens are in build/fpga/sw.
#   boot.sh       the software is put in RAM, which saves an hour: status, scanner check, save a file, power off;
#                 then a second start with the same card, where the file must still be there
#   boot.sh card  the boot ROM loads and checks everything from the card, then status and power off
set -euo pipefail
cd "$(dirname "$0")/../.."; R=$PWD; O=$R/build/fpga/sw; L=$R/build/linux
python3 scripts/mkboot.py --header $O/linux.sig 0x80000000:$L/fw_jump.bin 0x80200000:$L/Image 0x87000000:$O/board.dtb
cd $O; printf 'status\n' > s.txt; printf 'power off\nyes\n' > e.txt
run() { local n=$1; shift; $R/build/g1r1sim-ddr --sd $n.img --ppm $n- --max-cycles 1500000000 "$@" --script "aurora> " e.txt > $n.log; grep -a "storage mounted on /data" $n.log; grep -a Goodbye $n.log; }
RAM=(--strap 2 --load 0x87FFE000 linux.sig --load 0x80000000 $L/fw_jump.bin --load 0x80200000 $L/Image --load 0x87000000 board.dtb)
if [ "${1:-}" = card ]; then
  cp sdcard.img card.img; run card --strap 1 --script "aurora> " s.txt; grep -a "boot: SD card" card.log
else
  cp sdcard.img ram.img
  run ram "${RAM[@]}" --script "aurora> " s.txt --send-after "aurora> " shell --send-after "# " scanner-check --send-after "# " "echo kept-it > /data/note" --send-after "# " exit
  grep -a "scanner picture: 0 of" ram.log; grep -a "fb0: 640x400" ram.log
  cp ram.img again.img; run again "${RAM[@]}" --send-after "aurora> " shell --send-after "# " "cat /data/note" --send-after "# " exit
  grep -a "^kept-it" again.log
fi
echo "boot.sh ${1:-}: PASS"
