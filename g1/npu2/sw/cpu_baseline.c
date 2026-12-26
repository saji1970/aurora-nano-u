/* The person detector on the CVA6 core of rev 1, without any engine: what the
 * NPU2 is measured against. C with the usual tricks: the bias holds the zero point,
 * 1 x 1 kernels are one unrolled dot product, the inner loops store nothing. -O3. */
#ifndef HOST
#include "../../rev1/sw/g1r1.h"
#endif
struct layer { int once, dw, H, W, C, Ho, Wo, Co, k, s, pt, pl, zi, zo, lo, hi; const int8_t *w; const int32_t *b, *m; const int8_t *r; };
#include "net.h"
static int8_t buf[2][128 * 1024] __attribute__((aligned(8)));
static void puts_(const char *s) { while (*s) { if (*s == '\n') uart_putc(UART0, '\r'); uart_putc(UART0, *s++); } }
static void dec(uint64_t v) { char b[21]; int i = 20; b[i] = 0; do b[--i] = '0' + v % 10; while (v /= 10); puts_(b + i); }
uint64_t trap(uint64_t c, uint64_t e) { puts_("trap "); dec(c); puts_(" at "); dec(e); R32(SYSCON) = 0xFA01; for (;;) ; }
static inline uint64_t cycles(void) { uint64_t v; asm volatile("csrr %0, mcycle" : "=r"(v)); return v; }

static inline __attribute__((always_inline)) int8_t scale(int32_t a, const struct layer *l, int c)
{
	int r = l->r[c]; int64_t p = (int64_t)a * l->m[c];
	int32_t q = (int32_t)((p + (1ll << 30)) >> 31), mask = (1 << r) - 1;
	int32_t v = (q >> r) + ((q & mask) > (mask >> 1) + (q < 0)) + l->zo;
	if (l->once) v = (int32_t)((p + (1ll << (30 + r))) >> (31 + r)) + l->zo;    /* fully connected: rounded once */
	return v < l->lo ? l->lo : v > l->hi ? l->hi : v;
}
/* The inner loops are functions of their own that store nothing on the way: a
 * store costs about 16 clocks on this chip (the cache writes through to RAM). */
/* one output pixel of a convolution; x: its n input values */
static __attribute__((noinline)) void point(const struct layer *l, const int8_t *x, int n, int8_t *out)
{
	const int8_t *w = l->w;
	for (int c = 0; c < l->Co; c++) {
		int32_t a = l->b[c]; const int8_t *v = x, *e = x + (n & ~3), *z = x + n;
		for (; v != e; w += 4, v += 4) { a += w[0] * v[0]; a += w[1] * v[1]; a += w[2] * v[2]; a += w[3] * v[3]; }
		for (; v != z; ) a += *w++ * *v++;
		out[c] = scale(a, l, c);
	}
}
/* 3 x 3 pixels, C channels each; p: the nine pixels */
static __attribute__((noinline)) void deep3(const struct layer *l, const int8_t *const *p, int8_t *out)
{
	int C = l->C; const int8_t *w = l->w;
	for (int c = 0; c < C; c++) {
		const int8_t *v = w + c; int32_t a = l->b[c];
		for (int i = 0; i < 9; i++, v += C) a += *v * p[i][c];
		out[c] = scale(a, l, c);
	}
}
static int8_t border[256], patch[256];
static void run(const struct layer *l, const int8_t *in, int8_t *out)
{
	int k = l->k, C = l->C; const int8_t *p[9];
	for (int i = 0; i < C; i++) border[i] = l->zi;
	for (int y = 0; y < l->Ho; y++) for (int x = 0; x < l->Wo; x++, out += l->Co) {
		for (int j = 0; j < k; j++) for (int i = 0; i < k; i++) {
			int yy = y * l->s - l->pt + j, xx = x * l->s - l->pl + i;
			p[j * k + i] = yy >= 0 && yy < l->H && xx >= 0 && xx < l->W ? in + (yy * l->W + xx) * C : border;
		}
		if (l->dw) { deep3(l, p, out); continue; }
		if (k == 1) { point(l, p[0], C, out); continue; }
		int n = 0;
		for (int i = 0; i < k * k; i++) for (int g = 0; g < C; g++) patch[n++] = p[i][g];
		point(l, patch, n, out);
	}
}
int main(void)
{
	uart_init(UART0, 115200 * 8);
	const int8_t *in = picture; uint64_t sum = 0;
	int n = sizeof net / sizeof *net;
	puts_("clocks per layer:\n");
	for (int i = 0; i < n; i++) {
		uint64_t t = cycles(); run(&net[i], in, buf[i & 1]); t = cycles() - t;
		in = buf[i & 1]; sum += t; dec(t); puts_("\n");
	}
	int ok = in[0] == expected[0] && in[1] == expected[1];
	puts_("clocks for one picture: "); dec(sum); puts_(ok ? ", scores right\n" : ", scores WRONG\n");
	R32(SYSCON) = ok ? 0x3333 : 0xFA01;
	for (;;) ;
}
