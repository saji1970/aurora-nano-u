/* The jobs of the glasses with and without the glasses instructions; clocks and check of the results.
 * JOBS: 1 pictures and encryption, 2 language model. Runs on rev 1's simulator and, with plat_cy.c,
 * on a Chipyard chip. */
#include "plat.h"
#include "glasses.h"
#include "aes.h"
#include "lang.h"
#ifndef FROM
#define FROM 0		/* first sentence, and first version of the model, to run */
#endif
#ifndef TO
#define TO 2
#endif
#ifndef FIRST
#define FIRST 0
#endif
#define DATA 0x82000000ul
#define NET  0x82100000ul		/* lang.net, length in front at NETLEN */
#define NET8 0x82500000ul
#define NETLEN 0x820FF000ul
#define csrr(r) ({ uint64_t v; asm volatile("csrr %0, " #r : "=r"(v)); v; })
static void puts_(const char *s) { while (*s) plat_putc(*s++); }
static void num(uint64_t v) { char b[24]; int n = 0; do b[n++] = '0' + v % 10; while (v /= 10); while (n) plat_putc(b[--n]); }
static uint64_t t0_, i0_;
static void begin(void) { asm volatile("fence"); i0_ = csrr(minstret); t0_ = csrr(mcycle); }
static void end(const char *what) { asm volatile("fence"); uint64_t t = csrr(mcycle) - t0_, i = csrr(minstret) - i0_; puts_(what); puts_(": "); num(t); puts_(" clocks, "); num(i); puts_(" instructions\n"); }

/* ---- text over a picture */
#define W 320
#define H 240
static uint16_t out[3][W * H] __attribute__((aligned(64)));
#define TEXTCOL 0xEF9E
static __attribute__((noinline)) void blend_plain(const uint16_t *p, const uint8_t *t, uint16_t *o)	/* as hud.c does it */
{
	const unsigned c = TEXTCOL;
	for (int i = 0; i < W * H; i++) {
		unsigned a = t[i], q = p[i], n = 255 - a;
		o[i] = a ? (((q >> 11) * n + (c >> 11) * a + 127) / 255) << 11 | (((q >> 5 & 63) * n + (c >> 5 & 63) * a + 127) / 255) << 5 | ((q & 31) * n + (c & 31) * a + 127) / 255 : q;
	}
}
/* the usual fast way: four pixels at once where there is no text or only text, else one multiplication
 * per pixel with the cover rounded to 33 steps */
static __attribute__((noinline)) void blend_tuned(const uint64_t *p, const uint32_t *t, uint64_t *o)
{
	const uint64_t full = TEXTCOL * 0x0001000100010001ul; const uint32_t c = (TEXTCOL | TEXTCOL << 16) & 0x07E0F81F;
	for (int i = 0; i < W * H / 4; i++) {
		uint32_t a = t[i]; uint64_t q = p[i], r = 0;
		if (!a) { o[i] = q; continue; }
		if (a == ~0u) { o[i] = full; continue; }
		#pragma GCC unroll 4
		for (int k = 0; k < 4; k++) {
			uint32_t l = ((a >> 8 * k & 255) + 4) >> 3, x = q >> 16 * k & 0xFFFF;
			x = (x | x << 16) & 0x07E0F81F; x = ((x * 32 + (c - x) * l + 0x02008010) >> 5) & 0x07E0F81F;
			r |= (uint64_t)((x | x >> 16) & 0xFFFF) << 16 * k;
		}
		o[i] = r;
	}
}
static __attribute__((noinline)) void blend_own(const uint64_t *p, const uint32_t *t, uint64_t *o)
{
	const uint64_t c = (uint64_t)TEXTCOL << 32;
	for (int i = 0; i < W * H / 4; i++) { uint32_t a = t[i]; uint64_t q = p[i]; o[i] = a ? ag_blend(q, a | c) : q; }
}
/* ---- what moved: one sum for each 16 x 16 pixels (8 x 8 in the small picture) */
static uint32_t cell[3][300];
static inline int luma(unsigned p) { return 2 * (p >> 11) + 2 * (p >> 5 & 63) + (p & 31); }
static __attribute__((noinline)) void diff_plain(const uint16_t *a, const uint16_t *b, int w, int h, int k, uint32_t *s)
{
	for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) { int d = luma(*a++) - luma(*b++); s[y / k * (w / k) + x / k] += d < 0 ? -d : d; }
}
#define L16 0x0001000100010001ul
static inline uint64_t luma4(uint64_t x) { return (((x >> 11) & 31 * L16) + ((x >> 5) & 63 * L16)) * 2 + (x & 31 * L16); }
static __attribute__((noinline)) void diff_tuned(const uint64_t *a, const uint64_t *b, int w, int h, int k, uint32_t *s)
{
	for (int y = 0; y < h; y++) for (int x = 0; x < w / k; x++) {
		uint64_t m = 0;
		for (int i = 0; i < k / 4; i++) {
			uint64_t d = (luma4(*a++) | 0x8000 * L16) - luma4(*b++), up = d >> 15 & L16, neg = (L16 - up) * 0xFFFF;
			m += ((d & 0x7FFF * L16) ^ (neg & 0x7FFF * L16)) + (neg & L16);
		}
		s[y / k * (w / k) + x] += (m * L16) >> 48;
	}
}
static __attribute__((noinline)) void diff_own(const uint64_t *a, const uint64_t *b, int w, int h, int k, uint32_t *s)
{
	for (int y = 0; y < h; y++) for (int x = 0; x < w / k; x++) {
		uint64_t m = 0;
		for (int i = 0; i < k / 4; i++) m += ag_diff(*a++, *b++);
		s[y / k * (w / k) + x] += m;
	}
}
static int same(const void *a, const void *b, unsigned n) { const uint64_t *x = a, *y = b; for (n /= 8; n--; ) if (*x++ != *y++) return 0; return 1; }
static int bad;
static void check(const char *s, int ok) { puts_("  "); puts_(s); puts_(ok ? ": same\n" : ": DIFFERENT\n"); bad |= !ok; }

static void pictures(void)
{
	const uint8_t *d = (void *)DATA;
	static const uint32_t where[2] = { 0x4C000, 0x60000 }; static const char *const nm[2] = { "text", "panel" };
	for (int r = 0; r < 2; r++) {
		puts_(nm[r]); puts_("\n");
		begin(); blend_plain((void *)d, d + where[r], out[0]); end(" blend plain");
		begin(); blend_tuned((void *)d, (void *)(d + where[r]), (void *)out[1]); end(" blend tuned");
		begin(); blend_own((void *)d, (void *)(d + where[r]), (void *)out[2]); end(" blend own");
		check("own and plain", same(out[0], out[2], sizeof out[0]));
		int worst = 0;
		for (int i = 0; i < W * H; i++) { int a = out[0][i] >> 5 & 63, b = out[1][i] >> 5 & 63; a = a > b ? a - b : b - a; if (a > worst) worst = a; }
		puts_("  tuned is off by at most "); num(worst); puts_(" of 63\n");
	}
	for (int r = 0; r < 2; r++) {
		const void *a = d + (r ? 0x74000 : 0), *b = d + (r ? 0x74000 + 9600 : 0x26000); int w = r ? 80 : W, h = r ? 60 : H, k = r ? 4 : 16;
		for (int i = 0; i < 3; i++) for (int j = 0; j < 300; j++) cell[i][j] = 0;
		puts_(r ? "movement 80 x 60\n" : "movement 320 x 240\n");
		begin(); diff_plain(a, b, w, h, k, cell[0]); end(" diff plain");
		begin(); diff_tuned(a, b, w, h, k, cell[1]); end(" diff tuned");
		begin(); diff_own(a, b, w, h, k, cell[2]); end(" diff own");
		check("own, tuned and plain", same(cell[0], cell[2], sizeof cell[0]) && same(cell[0], cell[1], sizeof cell[0]));
		uint32_t top = 0, at = 0; for (int j = 0; j < 300; j++) if (cell[2][j] > top) top = cell[2][j], at = j;
		puts_("  most movement in column "); num(at % 20); puts_(", row "); num(at / 20); puts_("\n");
	}
	static const uint32_t key[4] = { 0x03020100, 0x07060504, 0x0B0A0908, 0x0F0E0D0C };	/* FIPS 197, C.1 */
	static uint32_t rk[44] __attribute__((aligned(8))); uint64_t x[2];
	aes_tables(); aes_key(key, rk);
	aes_c(rk, 0x7766554433221100, 0xFFEEDDCCBBAA9988, x);
	puts_("encryption, AES-128, 8 KB\n"); check("FIPS 197 example", x[0] == 0x30047B6AD8E0C469ul && x[1] == 0x5AC5B47080B7CDD8ul);
	const uint64_t *in = (void *)d;
	uint64_t *o = (void *)out[0], *q = (void *)out[1];
	begin(); for (int i = 0; i < 1024; i += 2) { aes_c(rk, i / 2, 7, x); o[i] = in[i] ^ x[0]; o[i + 1] = in[i + 1] ^ x[1]; } end(" aes plain");
#ifdef ZKN
	begin(); for (int i = 0; i < 1024; i += 2) { aes_hw((void *)rk, i / 2, 7, x); q[i] = in[i] ^ x[0]; q[i + 1] = in[i + 1] ^ x[1]; } end(" aes standard instructions");
	check("both", same(o, q, 8192));
#else
	(void)q;
#endif
}

static const char *const line[] = { "grab a shot of this", "let headquarters know that the north gate is open and two people went inside" };
int lang_init_s8(const void *, size_t), lang_read_s8(const char *, struct lang *), lang_init_d8(const void *, size_t), lang_read_d8(const char *, struct lang *);
#ifdef COUNT_MATRIX
extern uint64_t matrix_clocks;
#endif
static void model(void)
{
	static const struct { const char *name; int (*init)(const void *, size_t), (*read)(const char *, struct lang *); unsigned long at; int len; } m[3] = {
		{ " lang float", lang_init, lang_read, NET, 0 }, { " lang 8-bit", lang_init_s8, lang_read_s8, NET8, 1 }, { " lang 8-bit own", lang_init_d8, lang_read_d8, NET8, 1 } };
	struct lang r[3];
	for (int j = 0; j < 3; j++) if (m[j].init((void *)m[j].at, ((volatile uint32_t *)NETLEN)[m[j].len])) { puts_("no model\n"); bad = 1; return; }
	for (int i = FROM; i < TO; i++) {
		puts_(line[i]); puts_("\n");
		for (int j = FIRST; j < 3; j++) { begin(); m[j].read(line[i], &r[j]); end(m[j].name); puts_("  "); puts_(r[j].intent); puts_(", "); num(r[j].sure * 10000); puts_(" / 10000\n");
#ifdef COUNT_MATRIX
			puts_("  of these in the multiplications: "); num(matrix_clocks); puts_("\n"); matrix_clocks = 0;
#endif
		}
		if (FIRST < 2) check("message", r[FIRST].from == r[2].from && r[FIRST].to == r[2].to && r[1].sure == r[2].sure);
	}
}
#ifdef COUNT_MATRIX
uint64_t matrix_clocks;
#endif
int bench_main(void)
{
	if (JOBS & 1) pictures();
	if (JOBS & 2) model();
	puts_(bad ? "FAIL\n" : "PASS\n");
	return bad;
}
