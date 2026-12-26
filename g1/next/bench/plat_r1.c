#include "plat.h"
#include "/work/repo/g1/rev1/sw/g1r1.h"
static int up;
void plat_putc(char c) { if (!up) { uart_init(UART0, 115200 * 8); up = 1; } if (c == '\n') uart_putc(UART0, '\r'); uart_putc(UART0, c); }
void plat_exit(int c) { R32(SYSCON) = 0x3333; for (;;) ; }
int bench_main(void);
void trap(uint64_t c, uint64_t e) { plat_putc('T'); plat_putc('0' + (c & 15)); plat_putc('\n'); R32(SYSCON) = 0xFA01; for (;;) ; }
void cmain(int h) { plat_exit(bench_main()); }
void *memset(void *d, int c, unsigned long n) { char *p = d; while (n--) *p++ = c; return d; }
void *memcpy(void *d, const void *s, unsigned long n) { char *p = d; const char *q = s; while (n--) *p++ = *q++; return d; }
