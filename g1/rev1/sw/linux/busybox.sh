#!/usr/bin/env bash
# Small static BusyBox (GPL-2.0) as the rescue shell: busybox.sh SRC OUT
set -euo pipefail
SRC="$1"; OUT="$2"; mkdir -p "$OUT"
APPLETS="ash cat ls ps free dmesg mount umount uname vi cp mv rm mkdir echo grep head tail df sync hexdump top kill sleep ifconfig route ping udhcpc"
[ "$OUT/applets.txt" -nt "$0" ] && exit 0
unset ARCH
make -s -C "$SRC" O="$OUT" allnoconfig > /dev/null
on() { sed -i "s|^# CONFIG_$1 is not set|CONFIG_$1=y|" "$OUT/.config"; }
on STATIC; on LFS; on FEATURE_EDITING; on SH_IS_ASH; on ASH_JOB_CONTROL; on FEATURE_VI_SAVE; on FEATURE_FANCY_SLEEP; on FLOAT_DURATION; on FEATURE_IFCONFIG_STATUS; on FEATURE_FANCY_PING; on ASH_TEST; on ASH_ECHO; on FEATURE_FANCY_HEAD; on FEATURE_FANCY_TAIL
for a in $APPLETS; do on "$(echo "$a" | tr a-z A-Z)"; done
sed -i "s|^CONFIG_CROSS_COMPILER_PREFIX=.*|CONFIG_CROSS_COMPILER_PREFIX=\"${CROSS_COMPILE:-riscv64-linux-gnu-}\"|" "$OUT/.config"
(yes "" || true) | make -s -C "$OUT" oldconfig > /dev/null 2>&1
make -s -C "$OUT" -j"$(nproc)" busybox > "$OUT/build.log" 2>&1 || { tail -20 "$OUT/build.log"; exit 1; }
echo "$APPLETS sh" > "$OUT/applets.txt"
