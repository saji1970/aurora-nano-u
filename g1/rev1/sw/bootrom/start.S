# Aurora G1 rev 1 boot ROM entry. Stack at the top of DRAM; nothing in the ROM
# program uses .data or .bss. main() returns the entry point, and execution
# continues there with a0 = hart id, a1 = device tree address.
    .section .text.start
    .globl _start
_start:
    csrw mie, zero
    la   t0, trap
    csrw mtvec, t0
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
