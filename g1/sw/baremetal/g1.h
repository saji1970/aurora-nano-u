// Aurora G1 SoC register map (revision 0).
#pragma once
#include <stdint.h>

#define G1_CLINT      0x02000000u
#define G1_PLIC       0x0C000000u
#define G1_UART       0x10000000u
#define G1_SYSCON     0x10100000u
#define G1_AUDIO      0x10200000u
#define G1_NPU        0x40000000u
#define G1_GPU        0x41000000u
#define G1_DRAM       0x80000000u

#define REG32(a)  (*(volatile uint32_t *)(uintptr_t)(a))
#define REG8(a)   (*(volatile uint8_t  *)(uintptr_t)(a))

#define CLINT_MSIP      REG32(G1_CLINT + 0x0000)
#define CLINT_MTIMECMP  REG32(G1_CLINT + 0x4000)
#define CLINT_MTIMECMPH REG32(G1_CLINT + 0x4004)
#define CLINT_MTIME     REG32(G1_CLINT + 0xBFF8)
#define CLINT_MTIMEH    REG32(G1_CLINT + 0xBFFC)

#define UART_THR  REG8(G1_UART + 0)
#define UART_LSR  REG8(G1_UART + 5)

#define NPU_W(i)     (G1_NPU + 0x000 + (i))
#define NPU_X(i)     (G1_NPU + 0x800 + (i))
#define NPU_Q(i)     (G1_NPU + 0xC00 + (i))
#define NPU_ACC(r)   REG32(G1_NPU + 0xD00 + 4 * (r))
#define NPU_CTRL     REG32(G1_NPU + 0xF00)   /* [0] start [1] int4 [2] relu [13:8] rows [19:16] chunks [28:24] shift */
#define NPU_STATUS   REG8(G1_NPU + 0xF04)    /* [0] busy [1] done */
#define NPU_WBASE    REG8(G1_NPU + 0xF05)
#define NPU_ID       REG8(G1_NPU + 0xF0F)

#define GPU_ID       REG32(G1_GPU + 0x00)
#define GPU_STATUS   REG32(G1_GPU + 0x04)
#define GPU_SCRATCH  REG32(G1_GPU + 0x08)

#define PLIC_PRIO(i)    REG32(G1_PLIC + 4 * (i))
#define PLIC_PENDING    REG32(G1_PLIC + 0x1000)
#define PLIC_ENABLE     REG32(G1_PLIC + 0x2000)
#define PLIC_THRESHOLD  REG32(G1_PLIC + 0x200000)
#define PLIC_CLAIM      REG32(G1_PLIC + 0x200004)
#define IRQ_UART 1
#define IRQ_NPU  2
#define IRQ_AUDIO 3
#define IRQ_GPU  4

#define NPU_IRQEN    REG32(G1_NPU + 0xF08)
#define SYS_GPIO_IN  REG32(G1_SYSCON + 0x0C)

#define AUD_CTRL     REG32(G1_AUDIO + 0x00)
#define AUD_STATUS   REG32(G1_AUDIO + 0x04)
#define AUD_TXDATA   REG32(G1_AUDIO + 0x08)
#define AUD_RXDATA   REG32(G1_AUDIO + 0x0C)
#define AUD_BCLKDIV  REG32(G1_AUDIO + 0x10)
#define AUD_PDMDIV   REG32(G1_AUDIO + 0x14)
#define AUD_ID       REG32(G1_AUDIO + 0x18)
