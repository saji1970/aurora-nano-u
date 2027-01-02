#!/bin/bash
# build.sh r1|cy JOBS NAME [flags]: build/NAME.bin (rev 1's simulator) or build/NAME.elf (Chipyard)
set -e; cd "$(dirname "$0")/.."; P=$1; J=$2; N=$3; shift 3
# riscv64-linux-gnu: it has the C headers that lang.c wants
SRC=${SRC:-sw/bench.c}
G="riscv64-linux-gnu-gcc -march=${MARCH:-rv64imafdc_zicsr_zifencei} -mabi=lp64d -mcmodel=medany -O2 -fno-math-errno -ffreestanding -fno-builtin -fno-common -fno-stack-protector -U_FORTIFY_SOURCE -static -no-pie -fno-pic -Wall -DAG_HW -DLANG_NO_FILES -Isw -I../../rev1/sw/os $*"
O=build/o-$N; mkdir -p $O; L=../../rev1/sw/os/lang.c
[ $P = r1 ] && C=-DCLEAR; $G $C -c sw/start.S -o $O/start.o; $G -w -c sw/plat_$P.c -o $O/plat.o; $G -DJOBS=$J -c $SRC -o $O/bench.o; $G -c $L -o $O/lang.o
echo 'int memcmp(const void *x, const void *y, unsigned long n) { const unsigned char *a = x, *b = y; for (; n--; a++, b++) if (*a != *b) return *a - *b; return 0; } unsigned long strlen(const char *s) { unsigned long n = 0; while (s[n]) n++; return n; }' | $G -xc -w -c - -o $O/str.o
$G -DLINEAR8=1 -Dlang_init=lang_init_s8 -Dlang_read=lang_read_s8 -c build/lang8.c -o $O/s8.o
$G -DLINEAR8=2 -Dlang_init=lang_init_d8 -Dlang_read=lang_read_d8 -c build/lang8.c -o $O/d8.o
S=; if [ $P = cy ]; then echo '.section .job,"aw"; .incbin "build/data.bin"; .if '$((J&2))'; .org 0xFF000; .incbin "build/net.len"; .org 0x100000; .incbin "../../rev1/lang/lang.net"; .org 0x500000; .incbin "build/lang8.net"; .endif' > $O/d.S; $G -c $O/d.S -o $O/d.o; S=$O/d.o; fi
$G -nostdlib -Wl,--build-id=none -Wl,--no-warn-rwx-segments -T sw/link.ld -o build/$N.elf $O/start.o $O/plat.o $O/bench.o $O/lang.o $O/s8.o $O/d8.o $O/str.o $S -lgcc
[ $P = cy ] || { riscv64-linux-gnu-objcopy -O binary build/$N.elf build/$N.bin; python3 ../../rev1/scripts/mkboot.py --header build/$N.sig 0x80000000:build/$N.bin; }
