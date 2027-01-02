    .section .text.start
    .globl _start
_start:
    li t0, 0x6000
    csrs mstatus, t0
    csrw fcsr, zero             # BOOM does not clear its rounding mode at reset
    la t0, tv
    csrw mtvec, t0
    csrw mie, zero
    csrr a0, mhartid
    li t0, 8
    bgeu a0, t0, 9f
    la sp, stacks
    addi t1, a0, 1
    slli t1, t1, 14
    add sp, sp, t1
    bnez a0, 5f
#ifdef CLEAR
    la t0, __bss_start
    la t1, __bss_end
1:  bgeu t0, t1, 5f
    sd zero, 0(t0)
    addi t0, t0, 8
    j 1b
#endif
5:  call cmain
9:  wfi
    j 9b
    .balign 4
tv: csrr a0, mcause
    csrr a1, mepc
    call trap
9:  j 9b
    .section .tohost, "aw", @progbits
    .balign 64
    .globl tohost
tohost: .dword 0
    .balign 64
    .globl fromhost
fromhost: .dword 0
    .bss
    .balign 64
stacks: .space 8 << 14
