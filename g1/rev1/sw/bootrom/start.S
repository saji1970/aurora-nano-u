# Aurora G1 rev 1 boot ROM entry. Stack at the top of DRAM; nothing in the ROM
# program uses .data or .bss. main() returns the entry point, and execution
# continues there with a0 = hart id, a1 = device tree address.
#
# After power-on the delays of the RAM bus are set first (rtl/g1r1_hyperram.sv). This part
# uses no memory, because until it is done there is none that can be trusted.
    .equ RAMCTL, 0x10600000
    .section .text.start
    .globl _start
_start:
    csrw mie, zero
    la   t0, trap
    csrw mtvec, t0
    call tune
    li   sp, 0x87FFFF00
    call main
    mv   t0, a0
    csrr a0, mhartid
    li   a1, 0x87000000
    fence.i
    jr   t0
    .balign 4
trap:
    csrr a0, mcause
    csrr a1, mepc
    call rom_trap
1:  wfi
    j    1b

# Three sweeps over all 32 settings, each followed by the middle of the longest row of settings
# that work: both delays together, then reading alone, then writing alone.
tune:
    mv   s8, ra
    li   s0, RAMCTL
    lw   t0, 8(s0)
    li   t1, 0x48524D31             # "HRM1": there are RAM chips, no FPGA board's memory
    bne  t0, t1, 9f
    lw   t0, 0x10(s0)
    bnez t0, 9f                     # done before, this is a restart
    li   s7, 0                      # the choice: writing << 8 | reading
    li   s6, 0                      # the sweep
    li   s9, 0
sweep:
    li   s1, 12                     # best row: start and length
    li   s2, 0
    li   s4, 0                      # row under way
    li   s5, 0                      # setting
1:  slli a0, s5, 8                  # sweep 0: both, 1: reading, 2: writing
    or   a0, a0, s5
    beqz s6, 2f
    mv   a0, s5
    li   t1, 0x1F00
    and  t0, s7, t1
    or   a0, a0, t0
    li   t0, 1
    beq  s6, t0, 2f
    slli a0, s5, 8
    andi t0, s7, 0x1F
    or   a0, a0, t0
2:  call try
    beqz a0, 3f
    addi s4, s4, 1
    ble  s4, s2, 4f
    mv   s2, s4
    sub  s1, s5, s4
    addi s1, s1, 1
    j    4f
3:  li   s4, 0
4:  addi s5, s5, 1
    li   t0, 32
    blt  s5, t0, 1b
    beqz s2, 5f                     # nothing works: stay with the middle
    addi t0, s2, -1
    srli t0, t0, 1
    add  s1, s1, t0
5:  slli t0, s1, 8                  # s1 = the choice of this sweep
    li   t1, 1
    beq  s6, t1, 6f
    andi s7, s7, 0x1F               # sweeps 0 and 2: writing
    or   s7, s7, t0
    slli t2, s2, 16
    or   s9, s9, t2
    li   t1, 2
    beq  s6, t1, 7f
    li   s9, 0
6:  li   t1, 0x1F00                 # sweeps 0 and 1: reading
    and  s7, s7, t1
    or   s7, s7, s1
    beqz s6, 7f
    or   s9, s9, s2
7:  addi s6, s6, 1
    li   t0, 3
    blt  s6, t0, sweep
    mv   a0, s7
    call try
    li   t0, 1 << 31
    or   s9, s9, t0
    slli a0, a0, 30                 # bit 31 done, bit 30 works; rows: writing [21:16], reading [5:0]
    or   s9, s9, a0
    sw   s9, 0x10(s0)
9:  jr   s8

# a0 = setting; returns 1 if both RAM chips keep what is written to them, else 0
try:
    sw   a0, 0x0C(s0)
    li   t0, 6                      # clear "no answer", set up again
    sw   t0, 0(s0)
1:  lw   t0, 0(s0)
    andi t0, t0, 1
    beqz t0, 1b
    li   a4, 0x9E3779B97F4A7C15     # a different series of numbers for each setting and sweep
    addi t0, a0, 77
    slli t1, s6, 20
    add  t0, t0, t1
    mul  a5, t0, a4
    li   a0, 1
    li   a6, 0                      # first write, then read
2:  mv   a3, a5
    li   a1, 0xC3FFF000             # chip 0, then chip 1, not through the cache
3:  li   t2, 8
4:  mul  a3, a3, a4
    srli t0, a3, 29
    xor  a3, a3, t0
    bnez a6, 5f
    sd   a3, 0(a1)
    j    6f
5:  ld   t0, 0(a1)
    beq  t0, a3, 6f
    li   a0, 0
6:  addi a1, a1, 8
    addi t2, t2, -1
    bnez t2, 4b
    li   t0, 0x4000000 - 64
    add  a1, a1, t0
    li   t0, 0xC8000000
    bltu a1, t0, 3b
    fence
    addi a6, a6, 1
    li   t0, 2
    blt  a6, t0, 2b
    lw   t0, 0(s0)
    andi t0, t0, 2
    beqz t0, 7f
    li   a0, 0
7:  ret
