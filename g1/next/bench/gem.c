/* The person detector on Gemmini, layer by layer. Layer shapes and weights are the
 * real ones; one scale per layer instead of one per channel, so scores are not
 * comparable. One small layer is checked against Gemmini's own C model. */
#include "plat.h"
#include <stdlib.h>
#include <stdio.h>
#include <math.h>
#define printf(...) ((void)0)
#define exit(c) plat_exit(90)
#include "include/gemmini.h"
struct layer { int once, dw, H, W, C, Ho, Wo, Co, k, s, pt, pl, zi, zo, lo, hi; const int8_t *w; const int32_t *b, *m; const int8_t *r; };
#include "net.h"
#include "gw.h"
static int8_t buf[2][48 * 48 * 16 + 64] __attribute__((aligned(64))), chk[36 * 128 + 64] __attribute__((aligned(64)));
static int8_t pic[96 * 96 * 3] __attribute__((aligned(64)));
static void puts_(const char *s) { while (*s) plat_putc(*s++); }
static void dec(uint64_t v) { char b[21]; int i = 20; b[i] = 0; do b[--i] = '0' + v % 10; while (v /= 10); puts_(b + i); }
static inline uint64_t cyc(void) { uint64_t v; asm volatile("fence; csrr %0, mcycle" : "=r"(v)); return v; }
static void lay(int i, int8_t *in, int8_t *out, int how) {
	const struct layer *l = &net[i]; float sc = l->m[0] / 2147483648.0f / (1 << l->r[0]); int p = l->k == 3 && l->Ho != 1 ? 1 : 0;
	if (l->dw) tiled_conv_dw_auto(1, l->H, l->W, l->C, l->Ho, l->Wo, l->s, p, l->k, in, gw[i], (acc_t *)l->b, out, RELU, sc, 1, 0, 0, how);
	else tiled_conv_auto(1, l->H, l->W, l->C, l->Co, l->Ho, l->Wo, l->s, 1, 1, p, l->k, 0, 0, 0, 0, 0, in, gw[i], l->b, out, RELU, sc, 1, 0, 0, how);
	if (how == WS) gemmini_fence();
}
int bench_main(void) {
	long xs = 0x18000; asm volatile("csrs mstatus, %0" :: "r"(xs)); gemmini_flush(0);
	puts_("start\n"); for (int i = 0; i < sizeof pic; i++) pic[i] = picture[i];
	int8_t *in = pic; uint64_t sum = 0; int n = sizeof net / sizeof *net;
	for (int i = 0; i < n; i++) { uint64_t t = cyc(); lay(i, in, buf[i & 1], WS); t = cyc() - t; in = buf[i & 1]; sum += t; dec(i); puts_(net[i].dw ? " dw " : " "); dec(t);
		if (i >= 20) { uint32_t h = 0; int m = net[i].Ho * net[i].Wo * net[i].Co; for (int j = 0; j < m; j++) h = h * 31 + (uint8_t)in[j]; puts_(" hash "); dec(h); } puts_("\n"); }
	puts_("RESULT gemmini_person cycles "); dec(sum); puts_("\n");
#ifdef MODEL
	lay(24, buf[0], buf[1], WS); lay(24, buf[0], chk, CPU); int bad = 0, nz = 0;
	for (int j = 0; j < 9 * 256; j++) { bad += buf[1][j] != chk[j]; nz += chk[j] != 0; }
	puts_("check layer 24: wrong "); dec(bad); puts_(" nonzero "); dec(nz); puts_("\n");
#endif
	puts_("end\n"); return 0;
}
