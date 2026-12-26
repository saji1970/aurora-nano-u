#!/usr/bin/env bash
# OpenSBI, Linux and the trial system in one file for +loadmem: out/boom.elf
#   SRC   folder with linux (6.12) and opensbi (1.6) sources; linux gets a drivers/aurora folder
#   DATA  output of g1/npu2/chip/tools/make_net.py DATA --photos PHOTOS 4
# The driver and the programs of NPU2 come from the copy of rev 1 that g1/npu2/chip/tree.sh makes.
set -euo pipefail
cd "$(dirname "$0")"; H=$PWD; O=${OUT:-$H/out}; TREE=${TREE:-$H/../../npu2/build/chip/g1/rev1}; DATA=${DATA:-$O/data}; SRC=${SRC:-/work/src}; X=riscv64-linux-gnu-; export ARCH=riscv CROSS_COMPILE=$X LOCALVERSION=
mkdir -p $O/drv; cp drv/* $TREE/sw/linux/drivers/{aurora_npu2.c,aurora_uapi.h} $O/drv/
CF="-O2 -static -march=rv64gc -I$O/drv -I$TREE/sw -w"
${X}gcc $CF -o $O/init sw/init.c; ${X}gcc $CF -o $O/npu2-check $TREE/sw/os/npu2_check.c; ${X}strip $O/init $O/npu2-check
cat > $O/list <<Q
dir /dev 755 0 0
nod /dev/console 600 0 0 c 5 1
dir /proc 755 0 0
dir /bin 755 0 0
dir /lib 755 0 0
file /init $O/init 755 0 0
file /bin/npu2-check $O/npu2-check 755 0 0
file /lib/person.net $DATA/person.net 644 0 0
file /lib/camera.bin $DATA/camera.bin 644 0 0
file /lib/expect.txt $DATA/expect.txt 644 0 0
Q
L=$SRC/linux; rm -rf $L/drivers/aurora; cp -r $O/drv $L/drivers/aurora
grep -q drivers/aurora $L/drivers/Kconfig || sed -i 's|^endmenu|source "drivers/aurora/Kconfig"\n\nendmenu|' $L/drivers/Kconfig
grep -q aurora/ $L/drivers/Makefile || echo 'obj-y += aurora/' >> $L/drivers/Makefile
KCONFIG_ALLCONFIG=$H/lx.config make -s -C $L O=$O/k allnoconfig
$L/scripts/config --file $O/k/.config --set-str INITRAMFS_SOURCE $O/list; make -s -C $L O=$O/k olddefconfig
grep '=y$' lx.config | while read -r l; do grep -qxF "$l" $O/k/.config || echo "missing: $l"; done
make -s -j${J:-4} -C $L O=$O/k Image
dtc -q -O dtb -o $O/boom.dtb boom.dts
make -s -j${J:-4} -C $SRC/opensbi O=$O/sbi PLATFORM=generic PLATFORM_RISCV_XLEN=64 PLATFORM_RISCV_ISA=rv64imafdc_zicsr_zifencei PLATFORM_RISCV_ABI=lp64d \
  FW_TEXT_START=0x80000000 FW_PAYLOAD=y FW_PAYLOAD_PATH=$O/k/arch/riscv/boot/Image FW_FDT_PATH=$O/boom.dtb FW_DYNAMIC=n FW_JUMP=n > $O/sbi.log 2>&1
cp $O/sbi/platform/generic/firmware/fw_payload.elf $O/boom.elf; ls -l $O/boom.elf $O/k/arch/riscv/boot/Image
