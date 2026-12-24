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
#define G1_MODEM      0x42000000u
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
#define IRQ_MODEM 5

#define NPU_IRQEN    REG32(G1_NPU + 0xF08)
#define SYS_GPIO_IN  REG32(G1_SYSCON + 0x0C)

#define AUD_CTRL     REG32(G1_AUDIO + 0x00)
#define AUD_STATUS   REG32(G1_AUDIO + 0x04)
#define AUD_TXDATA   REG32(G1_AUDIO + 0x08)
#define AUD_RXDATA   REG32(G1_AUDIO + 0x0C)
#define AUD_BCLKDIV  REG32(G1_AUDIO + 0x10)
#define AUD_PDMDIV   REG32(G1_AUDIO + 0x14)
#define AUD_ID       REG32(G1_AUDIO + 0x18)

// 5G modem subsystem (rtl/modem/g1_modem_ss.v)
#define MDM_REG(o)    REG32(G1_MODEM + (o))
#define MDM_ID        MDM_REG(0x00)
#define MDM_CAPS      MDM_REG(0x04)
#define MDM_CTRL      MDM_REG(0x08)
#define MDM_STATUS    MDM_REG(0x0C)
#define MDM_EVENT     MDM_REG(0x10)
#define MDM_IRQEN     MDM_REG(0x14)
#define MDM_THRESH    MDM_REG(0x18)
#define MDM_SAMPLES   MDM_REG(0x1C)
#define MDM_PSS_NID2  MDM_REG(0x20)
#define MDM_PSS_POS   MDM_REG(0x24)
#define MDM_PSS_METRIC MDM_REG(0x28)
#define MDM_A_I       MDM_REG(0x30)
#define MDM_A_Q       MDM_REG(0x34)
#define MDM_B_I       MDM_REG(0x38)
#define MDM_B_Q       MDM_REG(0x3C)
#define MDM_NCO_INC   MDM_REG(0x40)
#define MDM_NCO_PHASE MDM_REG(0x44)
#define MDM_FFT_ADDR  MDM_REG(0x48)
#define MDM_SSS_NID1  MDM_REG(0x50)
#define MDM_SSS_BEST  MDM_REG(0x54)
#define MDM_SSS_SECOND MDM_REG(0x58)
#define MDM_RING(i)   MDM_REG(0x2000 + 4 * (i))
#define MDM_FFT(i)    MDM_REG(0x4000 + 4 * (i))
#define MDM_SSS_SOFT(i) MDM_REG(0x5000 + 4 * (i))
#define MDM_START_SEARCH 1
#define MDM_START_FFT    2
#define MDM_START_SSS    4
#define MDM_EV_CAPTURE   1
#define MDM_EV_FFT       2
#define MDM_EV_SSS       4
// baseband slot
#define BBS_ID        MDM_REG(0x8000)
#define BBS_STATUS    MDM_REG(0x8004)
#define BBS_PWR       MDM_REG(0x8008)
#define BBS_SCRATCH   MDM_REG(0x800C)
#define BBS_TX        MDM_REG(0x8010)
#define BBS_LEVELS    MDM_REG(0x8014)
#define BBS_RX        MDM_REG(0x8018)
