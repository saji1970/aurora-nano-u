/* Does the processor round like the standard says? 20,000 values through fcvt.w.s (to nearest, ties to even; and
 * toward zero), fmax, fdiv and fused multiply-add. Prints one checksum each: compare with QEMU (-DHOST). */
#include <stdint.h>
#ifdef HOST
#include <stdio.h>
#define plat_putc putchar
#else
#include "plat.h"
#endif
static void puts_(const char *s) { while (*s) plat_putc(*s++); }
static void num(uint64_t v) { char b[24]; int n = 0; do b[n++] = '0' + v % 10; while (v /= 10); while (n) plat_putc(b[--n]); }
static uint32_t rnd = 1; static uint32_t r32(void) { rnd = rnd * 1664525u + 1013904223u; return rnd >> 8; }
static uint32_t bits(float f) { union { float f; uint32_t u; } v = { f }; return v.u; }
int bench_main(void)
{
	static const float v[10] = { .5f, 1.5f, 2.5f, -.5f, -1.5f, -2.5f, .49999997f, 3.7f, -3.2f, 126.5f };
	for (int i = 0; i < 10; i++) { long r; asm("fcvt.w.s %0, %1, rne" : "=r"(r) : "f"(v[i])); if (r < 0) { plat_putc('-'); r = -r; } num(r); plat_putc(' '); }
	uint64_t h[7] = { 0 };
	for (int i = 0; i < 20000; i++) {
		float a = ((int)(r32() % 2000001) - 1000000) * (1 / 4096.f), b = ((int)(r32() % 2000001) - 1000000) * (1 / 65536.f), c, d; long r, z, k;
		asm("fcvt.w.s %0, %1, rne" : "=r"(r) : "f"(a)); asm("fcvt.w.s %0, %1, rtz" : "=r"(z) : "f"(a)); asm("fmax.s %0, %1, %2" : "=f"(c) : "f"(a), "f"(b));
		asm("fdiv.s %0, %1, %2" : "=f"(d) : "f"(a), "f"(b + 100)); float m; asm("fmadd.s %0, %1, %2, %3" : "=f"(m) : "f"(a), "f"(b), "f"(c));
		asm("fcvt.w.s %0, %1, rne" : "=r"(k) : "f"(a * b)); float q; asm("fcvt.s.l %0, %1" : "=f"(q) : "r"((long)r32() * 77 - 300000000));
		h[0] = h[0] * 31 + r; h[1] = h[1] * 31 + z; h[2] = h[2] * 31 + bits(c); h[3] = h[3] * 31 + bits(d); h[4] = h[4] * 31 + bits(m); h[5] = h[5] * 31 + k; h[6] = h[6] * 31 + bits(q);
	}
	for (int i = 0; i < 7; i++) { puts_("\n"); num(h[i] & 0xFFFFFFFF); }
	puts_("\nPASS\n"); return 0;
}
#ifdef HOST
int main(void) { return bench_main(); }
#endif
