#!/usr/bin/env bash
# Build everything that runs on the simulated Aurora G1 rev 1:
#   OpenSBI 1.6, Linux 6.12 with the Aurora drivers, the Aurora OS user space.
# Output: build/linux/{fw_jump.bin,Image,aurora-g1r1.dtb,initramfs.cpio}
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
REV1="$(cd "$HERE/../.." && pwd)"
OUT="$REV1/build/linux"
SRC="${SRC:-$REV1/build/src}"
CROSS="${CROSS:-riscv64-linux-gnu-}"
export LOCALVERSION="" ARCH=riscv CROSS_COMPILE="$CROSS"
J="-j${JOBS:-$(nproc)}"
mkdir -p "$OUT" "$SRC"

fetch() { [ -d "$SRC/$1" ] || git -c advice.detachedHead=false clone -q --depth 1 --branch "$2" "$3" "$SRC/$1"; }
fetch linux   v6.12         https://github.com/torvalds/linux.git
fetch opensbi v1.6          https://github.com/riscv-software-src/opensbi.git
fetch busybox 1_36_stable   https://github.com/mirror/busybox.git

# 1. device tree and firmware
dtc -q -I dts -O dtb -o "$OUT/aurora-g1r1.dtb" "$HERE/aurora-g1r1.dts"
make -s $J -C "$SRC/opensbi" O="$OUT/opensbi" PLATFORM=generic PLATFORM_RISCV_XLEN=64 PLATFORM_RISCV_ISA=rv64imafdc_zicsr_zifencei \
  PLATFORM_RISCV_ABI=lp64d FW_TEXT_START=0x80000000 FW_JUMP=y FW_JUMP_ADDR=0x80200000 FW_DYNAMIC=n FW_PAYLOAD=n > "$OUT/opensbi.log" 2>&1
cp "$OUT/opensbi/platform/generic/firmware/fw_jump.bin" "$OUT/"

# 2. Aurora OS user space and the rescue shell
make -s -C "$REV1/sw/os" CROSS="$CROSS" OUT="$OUT/os" UAPI="$HERE/drivers"
"$HERE/busybox.sh" "$SRC/busybox" "$OUT/busybox"

# 3. root file system in RAM
cat > "$OUT/initramfs.list" <<EOF
dir /dev 755 0 0
nod /dev/console 600 0 0 c 5 1
dir /proc 755 0 0
dir /sys 755 0 0
dir /tmp 1777 0 0
dir /data 755 0 0
dir /bin 755 0 0
dir /lib 755 0 0
file /lib/person.net $REV1/build/person.net 644 0 0
file /lib/lang.net $REV1/lang/lang.net 644 0 0
dir /apps 755 0 0
file /init $OUT/os/init 755 0 0
file /bin/aurora $OUT/os/aurora 755 0 0
file /bin/npu2-check $OUT/os/npu2-check 755 0 0
file /bin/scanner-check $OUT/os/scanner-check 755 0 0
file /bin/netd $REV1/sw/os/netd.sh 755 0 0
file /bin/netup $REV1/sw/os/netup.sh 755 0 0
file /bin/busybox $OUT/busybox/busybox 755 0 0
EOF
# the apps that come with it; more can be put on the storage, in /data/apps
for d in "$REV1"/sw/apps/*/; do
  a="$(basename "$d")"; echo "dir /apps/$a 755 0 0"
  for f in "$d"*; do m=644; [ "$(basename "$f")" = run ] && m=755; echo "file /apps/$a/$(basename "$f") $f $m 0 0"; done
done >> "$OUT/initramfs.list"
for a in $(cat "$OUT/busybox/applets.txt"); do echo "slink /bin/$a busybox 777 0 0"; done >> "$OUT/initramfs.list"

# 4. kernel, with the Aurora drivers copied into drivers/aurora
rm -rf "$SRC/linux/drivers/aurora"; cp -r "$HERE/drivers" "$SRC/linux/drivers/aurora"
cp "$REV1/sw/jpeg.h" "$SRC/linux/drivers/aurora/"
grep -q drivers/aurora "$SRC/linux/drivers/Kconfig" || sed -i 's|^endmenu|source "drivers/aurora/Kconfig"\n\nendmenu|' "$SRC/linux/drivers/Kconfig"
grep -q aurora/ "$SRC/linux/drivers/Makefile" || echo 'obj-y += aurora/' >> "$SRC/linux/drivers/Makefile"
# The scanner's port is open to programs as /dev/spidev1.0 until a scanner is chosen.
grep -q aurora,scanner "$SRC/linux/drivers/spi/spidev.c" || sed -i \
  -e '/^static const struct of_device_id spidev_dt_ids/a\\t{ .compatible = "aurora,scanner", .data = \&spidev_of_check },' \
  -e '/^static const struct spi_device_id spidev_spi_ids/a\\t{ .name = "scanner" },' "$SRC/linux/drivers/spi/spidev.c"
# Uncached DMA memory comes from a fixed pool (our core has no page-based memory
# types). Linux allows that, but not together with Zicbom, which we also have.
sed -i '/^config DMA_GLOBAL_POOL/,/^$/{/DMA_DIRECT_REMAP/d}' "$SRC/linux/kernel/dma/Kconfig"
KCONFIG_ALLCONFIG="$HERE/aurora_g1r1.config" make -s -C "$SRC/linux" O="$OUT/kbuild" allnoconfig
"$SRC/linux/scripts/config" --file "$OUT/kbuild/.config" --set-str INITRAMFS_SOURCE "$OUT/initramfs.list"
make -s -C "$SRC/linux" O="$OUT/kbuild" olddefconfig
# a misspelt or unmet option would vanish silently
while IFS= read -r l; do grep -qxF "$l" "$OUT/kbuild/.config" || echo "warning: not in the final config: $l"; done \
  < <(grep '=y$' "$HERE/aurora_g1r1.config")
make -s $J -C "$SRC/linux" O="$OUT/kbuild" Image
cp "$OUT/kbuild/arch/riscv/boot/Image" "$OUT/"
ls -l "$OUT/fw_jump.bin" "$OUT/Image" "$OUT/aurora-g1r1.dtb"
