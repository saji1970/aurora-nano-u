/* How long would the AI engine NPU2 need for the language model's multiplications? Each matrix runs as a
 * 1 x 1 convolution over a "picture" of one row, one pixel per word. Made-up weights, the model's sizes; the
 * results are checked against the same arithmetic in C. Rev 1's NPU2, unchanged. */
#include "plat.h"
#include "../../../rev1/sw/g1r1.h"
#define NPU2 0x43040000ul
#define csrr(r) ({ uint64_t v; asm volatile("csrr %0, " #r : "=r"(v)); v; })
static void puts_(const char *s) { while (*s) plat_putc(*s++); }
static void num(uint64_t v) { char b[24]; int n = 0; do b[n++] = '0' + v % 10; while (v /= 10); while (n) plat_putc(b[--n]); }
#define MEM 0x83000000ul
#define UNC(p) ((p) + 0x40000000ul)
static uint32_t rnd = 1; static uint32_t r32(void) { rnd = rnd * 1664525u + 1013904223u; return rnd >> 8; }
static int32_t scale(int32_t x, int32_t q, int s)	/* as TensorFlow Lite: rounds twice */
{
	int64_t p = (int64_t)x * q; int32_t h = (p + (p >= 0 ? 1 << 30 : 1 - (1 << 30))) / (1ll << 31);
	int32_t m = (1 << s) - 1, r = h & m, t = (m >> 1) + (h < 0); h = (h >> s) + (r > t);
	return h > 127 ? 127 : h < -128 ? -128 : h;
}
static uint64_t layer(int in, int out, int n, int *wrong)
{
	volatile uint64_t *l = (void *)UNC(MEM), *wt = (void *)UNC(MEM + 4096), *x = (void *)UNC(MEM + 0x80000), *y = (void *)UNC(MEM + 0xA0000);
	int gi = in / 8, go = (out + 7) / 8, p = 0; const int32_t q = 0x50000000; const int sh = 9;
	rnd = in * out + n;
	for (int t = 0; t < go; t++) {
		for (int c = 0; c < 8; c++) wt[p++] = (uint64_t)q << 32 | (uint32_t)(int32_t)((int)(r32() % 20000) - 10000);
		wt[p++] = 0x0101010101010101ul * sh;
		for (int i = 0; i < gi * 8; i++) wt[p++] = (uint64_t)r32() << 40 ^ (uint64_t)r32() << 20 ^ r32();
	}
	for (int i = 0; i < n * gi; i++) x[i] = (uint64_t)r32() << 40 ^ (uint64_t)r32() << 20 ^ r32();
	int oat = n * gi;
	uint64_t cmd[4][6] = {
		{ 1, 0, 0, 0, UNC(MEM + 0x80000), n * gi },
		{ 3 | 0x80ull << 8 | 0x7Full << 16 | 1ull << 40 | 1ull << 44, n | 1ull << 16 | (uint64_t)n << 32 | 1ull << 48,
		  gi | (uint64_t)go << 8 | (uint64_t)(n * gi) << 32 | (uint64_t)gi << 48, (n * gi) | (uint64_t)oat << 16 | (uint64_t)go << 32, UNC(MEM + 4096), 0 },
		{ 2, 0, (uint64_t)oat << 16, 0, UNC(MEM + 0xA0000), n * go }, { 0 } };
	for (int i = 0; i < 4; i++) for (int j = 0; j < 8; j++) l[i * 8 + j] = j < 6 ? cmd[i][j] : 0;
	R32(NPU2 + 8) = UNC(MEM); R32(NPU2 + 4) = 6; R32(NPU2) = 1;
	uint64_t t0 = csrr(mcycle); while (!(R32(NPU2 + 4) & 6)) if (csrr(mcycle) - t0 > 3000000) { puts_("hangs\n"); *wrong += 1; return 0; }
	uint64_t clk = R32(NPU2 + 0xC);
	for (int k = 0; k < n; k += n - 1) for (int o = 0; o < out; o += 5) {		/* a sample: first and last word */
		int b = o / 8 * (9 + gi * 8), s = (int32_t)wt[b + o % 8];
		for (int i = 0; i < in; i++) s += (int8_t)(wt[b + 9 + i / 8 * 8 + o % 8] >> i % 8 * 8) * (int8_t)(x[k * gi + i / 8] >> i % 8 * 8);
		if (scale(s, q, sh) != (int8_t)(y[k * go + o / 8] >> o % 8 * 8)) ++*wrong;
	}
	return clk;
}
int bench_main(void)
{
	static const int l[5][3] = { { 128, 128, 1 }, { 128, 384, 3 }, { 128, 128, 3 }, { 128, 256, 3 }, { 256, 128, 3 } };
	int wrong = 0;
	for (int n = 6; n <= 15; n += 9) {
		uint64_t sum = 0;
		for (int i = 0; i < 5; i++) { uint64_t c = layer(l[i][0], l[i][1], n, &wrong); num(l[i][0]); puts_(" -> "); num(l[i][1]); puts_(": "); num(c); puts_(" clocks\n"); sum += c * l[i][2]; }
		num(n); puts_(" words, whole model: "); num(sum); puts_(" clocks in NPU2\n");
	}
	puts_("wrong results: "); num(wrong); puts_(wrong ? "\nFAIL\n" : "\nPASS\n");
	return wrong;
}
