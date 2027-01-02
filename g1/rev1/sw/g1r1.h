/* Aurora G1 rev 1 memory map, for boot ROM and bare-metal code. */
#ifndef G1R1_H
#define G1R1_H
#include <stdint.h>
#define R32(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define R8(a)  (*(volatile uint8_t *)(uintptr_t)(a))
#define CLINT    0x02000000ul
#define PLIC     0x0C000000ul
#define UART0    0x10000000ul
#define UART1    0x10010000ul
#define SYSCON   0x10100000ul
#define GPIO     0x10110000ul          /* DesignWare register map */
#define SPI0     0x10300000ul
#define SPI1     0x10310000ul          /* fingerprint or iris scanner */
#define USB      0x10400000ul
#define EMMC     0x10500000ul
#define NPU      0x40000000ul
#define DISPLAY  0x43000000ul
#define CAMERA   0x43010000ul
#define PANEL    0x43020000ul
#define IMAGE    0x43030000ul
#define RAMCTL   0x10600000ul
#define DRAM     0x80000000ul
#define DTB_ADDR 0x87000000ul
#define SPLASH   0x87F00000ul          /* start-up picture, 640 x 480 RGB565 */
#define UNCACHED(p) ((uintptr_t)(p) + 0x40000000ul)
#define CPU_HZ   48000000ul

static inline void uart_init(unsigned long u, unsigned baud)
{
	unsigned div = (CPU_HZ + 8 * baud) / (16 * baud);
	R8(u + 3) = 0x83; R8(u + 0) = div & 0xFF; R8(u + 1) = div >> 8;
	R8(u + 3) = 0x03; R8(u + 2) = 0x07;
}
static inline void uart_putc(unsigned long u, char c)
{
	while (!(R8(u + 5) & 0x20)) ;
	R8(u) = c;
}
#endif
