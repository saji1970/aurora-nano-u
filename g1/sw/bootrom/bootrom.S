# Aurora G1 boot ROM (0x0000_1000).
# Hands over to the image in DRAM the way RISC-V boot loaders do:
#   a0 = hart id, a1 = device tree address, jump to 0x8000_0000.
# On silicon this stage would also bring up the clocks and the LPDDR5X
# controller and load the next stage from flash; in revision 0 the image
# is already in DRAM (put there by the simulator or the FPGA loader).
    .section .text
    .globl _start
_start:
    csrr  a0, mhartid
    li    a1, 0x83F00000        # device tree, last 1 MB of the 64 MB DRAM
    li    t0, 0x80000000
    jr    t0
