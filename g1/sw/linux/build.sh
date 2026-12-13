#!/usr/bin/env bash
# Build the Aurora G1 revision-0 Linux image from source:
#   Linux 6.8 (RV32, no MMU, machine mode) + /init + device tree.
# Output: g1/build/linux/{Image,aurora-g1.dtb}
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
G1="$(cd "$HERE/../.." && pwd)"
OUT="$G1/build/linux"
LINUX_SRC="${LINUX_SRC:-$G1/build/linux-src}"
CROSS="${CROSS:-riscv64-unknown-elf-}"
JOBS="${JOBS:-$(nproc)}"
mkdir -p "$OUT"

if [ ! -f "$LINUX_SRC/Makefile" ]; then
  git clone --depth 1 --branch v6.8 https://github.com/torvalds/linux.git "$LINUX_SRC"
fi

# 1. user space: /init as a bFLT executable
"${CROSS}gcc" -march=rv32ima_zicsr -mabi=ilp32 -mcmodel=medany -fno-pic -O2 -ffreestanding \
  -fno-builtin -fno-jump-tables -nostdlib -static -T "$HERE/init.ld" \
  -o "$OUT/init.elf" "$HERE/init.c"
"${CROSS}objcopy" -O binary "$OUT/init.elf" "$OUT/init.bin"
python3 "$HERE/flatten.py" "$OUT/init.bin" "$OUT/init"
sed "s|@INIT@|$OUT/init|" "$HERE/initramfs.list" > "$OUT/initramfs.list"

# 2. kernel
cp "$HERE/aurora_g1_defconfig" "$LINUX_SRC/arch/riscv/configs/aurora_g1_defconfig"
make -C "$LINUX_SRC" O="$OUT/kbuild" ARCH=riscv CROSS_COMPILE="$CROSS" aurora_g1_defconfig >/dev/null
"$LINUX_SRC/scripts/config" --file "$OUT/kbuild/.config" --set-str INITRAMFS_SOURCE "$OUT/initramfs.list"
make -C "$LINUX_SRC" O="$OUT/kbuild" ARCH=riscv CROSS_COMPILE="$CROSS" olddefconfig >/dev/null
make -C "$LINUX_SRC" O="$OUT/kbuild" ARCH=riscv CROSS_COMPILE="$CROSS" -j"$JOBS" Image
cp "$OUT/kbuild/arch/riscv/boot/Image" "$OUT/Image"

# 3. device tree
dtc -I dts -O dtb -o "$OUT/aurora-g1.dtb" "$HERE/aurora-g1.dts"
ls -l "$OUT/Image" "$OUT/aurora-g1.dtb" "$OUT/init"
