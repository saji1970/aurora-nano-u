#!/bin/bash
# build.sh OUT_DIR (after data.py): eye_boom.elf
set -e; H=$(cd $(dirname $0); pwd); B=$H/../../bench; source /work/env.sh; cd $1
CC="riscv64-unknown-elf-gcc -march=rv64imafdc_zicsr_zifencei -mabi=lp64d -mcmodel=medany -O2 -ffreestanding -fno-builtin -w -I$B"
$CC -nostdlib -T $B/link.ld -o eye_boom.elf $B/start.S $B/plat_cy.c $H/eye_boom.c $H/data.S -lgcc
riscv64-unknown-elf-size eye_boom.elf
