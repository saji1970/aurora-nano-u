#!/usr/bin/env bash
# The software for the board's slower chip, in build/fpga/sw: boot ROM, self-tests and device trees with the
# chip's clock changed from 48 MHz to MHZ. Nothing in sw/ changes. The Linux image itself is the same one.
#   [MHZ=31] fpga/k7325t/software.sh
set -euo pipefail
cd "$(dirname "$0")/../.."; MHZ=${MHZ:-31}; O=build/fpga/sw; C=${CROSS:-riscv64-unknown-elf-}
rm -rf $O; mkdir -p $O; cp -r sw $O/src; S=$O/src
sed -i "s/CPU_HZ   48000000ul/CPU_HZ   ${MHZ}000000ul/" $S/g1r1.h; grep -q "CPU_HZ   ${MHZ}000000ul" $S/g1r1.h
M="-march=rv64imafdc_zicsr_zifencei -mabi=lp64d -mcmodel=medany -ffreestanding -fno-builtin -nostdlib"
make -s build/boot_key.hex; cp build/boot_key.hex $O/
${C}gcc $M -Os -T $S/bootrom/bootrom.ld -o $O/bootrom.elf $S/bootrom/start.S $S/bootrom/bootrom.c
${C}objcopy -O binary $O/bootrom.elf $O/bootrom.bin; python3 ../scripts/bin2hex.py $O/bootrom.bin > $O/bootrom.hex
for p in 1 2 4; do
  ${C}gcc $M -O2 -DPARTS=$p -T $S/baremetal/link.ld -o $O/tests-$p.elf $S/baremetal/start.S $S/baremetal/tests.c -lgcc
  ${C}objcopy -O binary $O/tests-$p.elf $O/tests-$p.bin; python3 scripts/mkboot.py --header $O/tests-$p.sig 0x80000000:$O/tests-$p.bin
done
# the picture goes to HDMI: parallel display on, serial display off, as in make rgb-boot
sed "s/clock-frequency = <48000000>/clock-frequency = <${MHZ}000000>/"';/^\t\tdisplay@43000000/,/^\t\t}/s/"disabled"/"okay"/; /^\t\tpanel@43020000/a\\t\t\tstatus = "disabled";' sw/linux/aurora-g1r1.dts > $O/board.dts
# the board has no built-in storage: the SD card takes its place, also for /data
sed -i 's/mmc0 = &emmc; mmc1 = &sdslot;/mmc0 = \&sdslot;/; /^\t\temmc: mmc@10500000/a\\t\t\tstatus = "disabled";' $O/board.dts
[ "$(grep -c 'mmc0 = &sdslot' $O/board.dts)" = 1 ]; [ "$(grep -A1 'emmc: mmc@' $O/board.dts | grep -c disabled)" = 1 ]
[ "$(grep -c "<${MHZ}000000>" $O/board.dts)" = "$(grep -c 'clock-frequency = <48000000>' sw/linux/aurora-g1r1.dts)" ]
dtc -q -I dts -O dtb -o $O/board.dtb $O/board.dts
echo "$O: chip clock $MHZ MHz"
