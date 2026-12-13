# Bare-metal start-up for the G1 tests: stack, bss, trap vector, main().
    .section .text.start
    .globl _start
_start:
    la    sp, _stack_top
    la    t0, trap_entry
    csrw  mtvec, t0
    la    t0, _bss_start
    la    t1, _bss_end
1:  bgeu  t0, t1, 2f
    sw    zero, 0(t0)
    addi  t0, t0, 4
    j     1b
2:  call  main
    # main returns the test result: 0 = pass
    li    t0, 0x10100000
    beqz  a0, 3f
    li    t1, 0xFA00
    or    t1, t1, a0
    sw    t1, 0(t0)
    j     .
3:  li    t1, 0x3333
    sw    t1, 0(t0)
    j     .

# Trap entry: save caller-saved registers, call trap_handler(mcause, mepc,
# mtval, frame), which returns the pc to resume at.
    .align 4
    .globl trap_entry
trap_entry:
    addi  sp, sp, -80
    sw    ra, 0(sp);  sw t0, 4(sp);  sw t1, 8(sp);  sw t2, 12(sp)
    sw    a0, 16(sp); sw a1, 20(sp); sw a2, 24(sp); sw a3, 28(sp)
    sw    a4, 32(sp); sw a5, 36(sp); sw a6, 40(sp); sw a7, 44(sp)
    sw    t3, 48(sp); sw t4, 52(sp); sw t5, 56(sp); sw t6, 60(sp)
    csrr  a0, mcause
    csrr  a1, mepc
    csrr  a2, mtval
    mv    a3, sp
    call  trap_handler
    csrw  mepc, a0
    lw    ra, 0(sp);  lw t0, 4(sp);  lw t1, 8(sp);  lw t2, 12(sp)
    lw    a0, 16(sp); lw a1, 20(sp); lw a2, 24(sp); lw a3, 28(sp)
    lw    a4, 32(sp); lw a5, 36(sp); lw a6, 40(sp); lw a7, 44(sp)
    lw    t3, 48(sp); lw t4, 52(sp); lw t5, 56(sp); lw t6, 60(sp)
    addi  sp, sp, 80
    mret
