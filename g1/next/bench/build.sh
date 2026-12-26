#!/bin/bash
# one set of objects for the jobs, two sets for the platforms
set -e; cd /work/bench; source /work/env.sh; mkdir -p o
CM=/work/chipyard/software/coremark/riscv-coremark/coremark
CC="riscv64-unknown-elf-gcc -march=rv64imafdc_zicsr_zifencei -mabi=lp64d -mcmodel=medany -O3 -ffreestanding -fno-builtin -fno-common -funroll-loops -w -I."
CMF="-include stddef.h -DHAS_STDIO=0 -DHAS_PRINTF=0 -Dee_printf=cm_printf -Dmain=cm_main -DPERFORMANCE_RUN=1 -DFLAGS_STR=\"x\" -DITERATIONS=${IT:-4} -I$CM"
for f in core_list_join core_main core_matrix core_state core_util; do $CC $CMF -c $CM/$f.c -o o/$f.o; done
$CC $CMF -c cmport.c -o o/cmport.o
$CC -c bench.c -o o/bench1.o; $CC -DHARTS=4 -c bench.c -o o/bench4.o
$CC -c start.S -o o/st_cy.o; $CC -DCLEAR -c start.S -o o/st_r1.o
$CC -c plat_cy.c -o o/p_cy.o; $CC -c plat_r1.c -o o/p_r1.o
L="$CC -nostdlib -T link.ld"; CO="o/core_list_join.o o/core_main.o o/core_matrix.o o/core_state.o o/core_util.o o/cmport.o"
$L -o cy1.elf o/st_cy.o o/p_cy.o o/bench1.o $CO -lgcc
$L -o cy4.elf o/st_cy.o o/p_cy.o o/bench4.o $CO -lgcc
$L -o r1.elf o/st_r1.o o/p_r1.o o/bench1.o $CO -lgcc; riscv64-unknown-elf-objcopy -O binary r1.elf r1.bin
riscv64-unknown-elf-size *.elf
# the person detector on Gemmini; -DMODEL also compares one layer with Gemmini's own C model
G=/work/chipyard/generators/gemmini/software/gemmini-rocc-tests
GC="riscv64-unknown-elf-gcc -march=rv64imafdc_zicsr_zifencei -mabi=lp64d -mcmodel=medany -O3 -w -fno-common -Igem -I$G -I."
sed '/^void \*mem/d' plat_cy.c > pg.c; $GC -ffreestanding -c pg.c -o o/pg.o
for v in "gem " "gemmodel -DMODEL"; do set -- $v; $GC $2 -c gem.c -o o/$1.o; $GC -nostartfiles -T link.ld -o $1.elf o/st_cy.o o/pg.o o/$1.o -lm -lc -lgcc --specs=nosys.specs; done
