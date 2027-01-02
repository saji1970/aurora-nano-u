#include "plat.h"
extern volatile uint64_t tohost, fromhost;
static char line[256] __attribute__((aligned(64))); static int n;
static volatile uint64_t mm[8] __attribute__((aligned(64)));
static void flush(void) { mm[0] = 64; mm[1] = 1; mm[2] = (uintptr_t)line; mm[3] = n; __sync_synchronize(); tohost = (uintptr_t)mm; while (!fromhost) ; fromhost = 0; __sync_synchronize(); n = 0; }
void plat_putc(char c) { line[n++] = c; if (c == '\n' || n == 255) flush(); }
void plat_exit(int c) { tohost = c << 1 | 1; for (;;) ; }
int bench_main(void); void worker(int) __attribute__((weak));
void trap(uint64_t c, uint64_t e) { plat_exit(100 + (c & 63)); }
void cmain(int h) { if (h) { if (worker) worker(h); for (;;) asm volatile("wfi"); } plat_exit(bench_main()); }
void *memset(void *d, int c, unsigned long n) { char *p = d; while (n--) *p++ = c; return d; }
void *memcpy(void *d, const void *s, unsigned long n) { char *p = d; const char *q = s; while (n--) *p++ = *q++; return d; }
