#!/usr/bin/env bash
# Aurora OS for QEMU's "virt" machine, to try it at normal speed. Same firmware,
# kernel version and user space as the chip; our own blocks are replaced by QEMU's
# devices and sw/emulator/blocks.c. Run sw/linux/build.sh first.
# Output: build/emulator/aurora-os/, a folder to copy to any computer with QEMU.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REV1="$(cd "$HERE/../.." && pwd)"
L="$REV1/build/linux"; B="$REV1/build/emulator"; OUT="$B/aurora-os"
SRC="${SRC:-$REV1/build/src}"; CROSS="${CROSS:-riscv64-linux-gnu-}"
export LOCALVERSION="" ARCH=riscv CROSS_COMPILE="$CROSS"
[ -f "$L/initramfs.list" ] || { echo "run sw/linux/build.sh first" >&2; exit 1; }
mkdir -p "$B" "$OUT"

# the voice: Flite from Carnegie Mellon University (its own free licence, see COPYING there)
F="$B/flite"; PIN=6c9f20dc915b17f5619340069889db0aa007fcdc
[ -d "$SRC/flite" ] || git clone -q https://github.com/festvox/flite.git "$SRC/flite"
if [ ! -f "$F/done-$PIN" ]; then
  rm -rf "$F"; mkdir -p "$F"; git -C "$SRC/flite" archive "$PIN" | tar x -C "$F"
  (cd "$F" && ./configure --host=riscv64-linux-gnu --with-audio=none --disable-sockets CC="${CROSS}gcc" AR="${CROSS}ar" RANLIB="${CROSS}ranlib" CFLAGS=-O2 && make) > "$B/flite.log" 2>&1 || { tail "$B/flite.log"; exit 1; }
  touch "$F/done-$PIN"
fi
FL="$(dirname "$(find "$F/build" -name libflite.a)")"

O="$REV1/sw/os"
"${CROSS}gcc" -O2 -Wall -Wextra -static -s -pthread -fno-math-errno -D_GNU_SOURCE -DAURORA_EMULATOR -DAURORA_VOICE=register_cmu_us_slt -I"$F/include" \
  -I"$REV1/sw/linux/drivers" -I"$L/os" -I"$O" -o "$B/aurora" \
  "$O"/{main,talk,words,apps,voice,speech,lang,hud,modem,npu,net,pins}.c "$HERE/blocks.c" -L"$FL" -lflite_cmu_us_slt -lflite_usenglish -lflite_cmulex -lflite -lm
sed "s|^file /bin/aurora .*|file /bin/aurora $B/aurora 755 0 0|" "$L/initramfs.list" > "$B/initramfs.list"
# Listening is only in the emulator for now: the chip has no driver for its microphone yet, see speech/README.md.
printf 'file /lib/%s %s 644 0 0\n' speech.net "$REV1/speech/speech.net" speech.lm "$REV1/speech/speech.lm" >> "$B/initramfs.list"

{ grep -vE 'AURORA_|_USB' "$REV1/sw/linux/aurora_g1r1.config"; cat "$HERE/virt.config"; } > "$B/all.config"
KCONFIG_ALLCONFIG="$B/all.config" make -s -C "$SRC/linux" O="$B/kbuild" allnoconfig
"$SRC/linux/scripts/config" --file "$B/kbuild/.config" --set-str INITRAMFS_SOURCE "$B/initramfs.list"
make -s -C "$SRC/linux" O="$B/kbuild" olddefconfig
while IFS= read -r l; do grep -qxF "$l" "$B/kbuild/.config" || echo "warning: not in the final config: $l"; done < <(grep '=y$' "$B/all.config")
make -s -j"${JOBS:-$(nproc)}" -C "$SRC/linux" O="$B/kbuild" Image
cp "$B/kbuild/arch/riscv/boot/Image" "$L/fw_jump.bin" "$OUT/"

# storage: the partition for /data alone, on a 32 MB card
mkdir -p "$B/data/photos"; echo "10.0.2.2 18473" > "$B/data/command-centre.txt"
truncate -s 0 "$B/data.img"; truncate -s 16M "$B/data.img"
mke2fs -q -F -t ext4 -L aurora-data -E root_owner=0:0 -d "$B/data" "$B/data.img"
python3 - "$B/data.img" "$OUT/storage-new.img" <<'P'
import struct, sys
fs = open(sys.argv[1], "rb").read()
mbr = bytearray(1 << 20); mbr[446:462] = struct.pack("<B3sB3sII", 0, b"\0\2\0", 0x83, b"\xfe\xff\xff", 2048, len(fs) // 512); mbr[510:512] = b"\x55\xaa"
open(sys.argv[2], "wb").write((bytes(mbr) + fs).ljust(32 << 20, b"\0"))
P
cp "$HERE/start.command" "$HERE/modem.py" "$HERE/README.txt" "$HERE/talk.py" "$HERE/talk.html" "$REV1/tools/command_centre.py" "$OUT/"
chmod +x "$OUT/start.command"
rm -rf "$OUT/apps"; mkdir "$OUT/apps"; cp "$REV1/docs/app-conversation.md" "$OUT/apps/HOW-TO.md"
(cd "$B" && rm -f aurora-os.zip && python3 -c "import shutil; shutil.make_archive('aurora-os', 'zip', '.', 'aurora-os')")
ls -l "$OUT" "$B/aurora-os.zip"
