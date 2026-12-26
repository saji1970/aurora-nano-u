/* The same jobs for every candidate core. Each prints clocks and instructions. */
#include "plat.h"
#ifndef HARTS
#define HARTS 1
#endif
#define ROWS (HARTS > 1 ? 24 : 96)   /* four cores are slow to simulate: a quarter of the picture */
#include "shrink.h"
struct layer { int once, dw, H, W, C, Ho, Wo, Co, k, s, pt, pl, zi, zo, lo, hi; const int8_t *w; const int32_t *b, *m; const int8_t *r; };
#include "net.h"
#include "nnin.h"
#ifndef HARTS
#define HARTS 1
#endif
#define border border_[hid()]
#define patch patch_[hid()]
static inline int hid(void) { if (HARTS == 1) return 0; long h; asm volatile("csrr %0, mhartid" : "=r"(h)); return h; }
#define NEND (HARTS > 1 ? 9 : 13)
#include "nnkern2.inc"
int coremark_run(void); extern uint64_t cm_cycles, cm_instr; extern int cm_iter, cm_ok;
static void puts_(const char *s) { while (*s) plat_putc(*s++); }
static void dec(uint64_t v) { char b[21]; int i = 20; b[i] = 0; do b[--i] = '0' + v % 10; while (v /= 10); puts_(b + i); }
static inline uint64_t cyc(void) { uint64_t v; asm volatile("fence; csrr %0, mcycle" : "=r"(v)); return v; }
static inline uint64_t ins(void) { uint64_t v; asm volatile("csrr %0, minstret" : "=r"(v)); return v; }
static uint64_t c0, i0;
static void go(void) { i0 = ins(); c0 = cyc(); }
static void done(const char *n, int ok) { uint64_t c = cyc() - c0, i = ins() - i0; puts_("RESULT "); puts_(n); puts_(" cycles "); dec(c); puts_(" instr "); dec(i); puts_(ok ? " ok\n" : " WRONG\n"); }

static int8_t nb[HARTS][2][12 * 12 * 64] __attribute__((aligned(64)));
static uint16_t cam[320 * 240] __attribute__((aligned(64))), small[HARTS][96 * 96] __attribute__((aligned(64)));
static int nn(int h) {
	const int8_t *in = nnin;
	for (int i = 7; i < NEND; i++) { run(&net[i], in, nb[h][i & 1]); in = nb[h][i & 1]; }
	uint32_t s = 0; for (int j = 0; j < net[NEND - 1].Ho * net[NEND - 1].Wo * net[NEND - 1].Co; j++) s = s * 31 + (uint8_t)in[j];
	return s == (NEND == 9 ? NNSUM8 : NNSUM);
}
#define BIG (1 << 20)
static uint64_t big[2][BIG / 8] __attribute__((aligned(64)));
static __attribute__((noinline)) uint64_t rd(const uint64_t *p, int n) { uint64_t s = 0; for (int i = 0; i < n; i += 4) s += p[i] + p[i + 1] + p[i + 2] + p[i + 3]; return s; }
static __attribute__((noinline)) void cp(uint64_t *restrict d, const uint64_t *restrict p, int n) { for (int i = 0; i < n; i += 4) { d[i] = p[i]; d[i+1] = p[i+1]; d[i+2] = p[i+2]; d[i+3] = p[i+3]; } }
static __attribute__((noinline)) uint64_t chase(int hops) { uint64_t j = 0; while (hops--) j = big[0][j]; return j; }

#if HARTS > 1
static volatile int start_, fin_[HARTS], okk[HARTS];
static void job(int j, int h) { okk[h] = j == 1 ? (shrink_96(cam, small[h]), 1) : j == 3 ? nn(h) : rd(big[0] + h * 16384, 16384) == 0; }
void worker(int h) { for (int j = 1; ; j++) { while (start_ != j) ; job(j, h); __sync_synchronize(); fin_[h] = j; } }
static void par(int j, const char *n) {
	go(); start_ = j; __sync_synchronize(); job(j, 0); int ok = okk[0];
	for (int h = 1; h < HARTS; h++) { while (fin_[h] != j) ; ok &= okk[h]; }
	done(n, ok);
}
#endif
int bench_main(void) {
	puts_("start\n");
	for (int i = 0; i < 320 * 240; i++) cam[i] = i * 40503u >> 5;
	go(); shrink_96(cam, small[0]); uint32_t s = 0; done("shrink", 1);
	for (int i = 0; i < 96 * 96; i++) s = s * 31 + small[0][i]; puts_("check "); dec(s); puts_("\n");
	int ok;
#if HARTS == 1
	go(); ok = nn(0); done("nn7-12", ok);
#endif
#if HARTS > 1
	par(1, "shrink_all"); go(); s = rd(big[1], 16384); done("read128K", s == 0); par(2, "read128K_all");
#ifdef ALL_NN
	par(3, "nn7-8_all");
#endif
#else
	coremark_run(); puts_("RESULT coremark"); puts_(" iterations "); dec(cm_iter); puts_(" cycles "); dec(cm_cycles); puts_(" instr "); dec(cm_instr); puts_(cm_ok ? " ok\n" : " WRONG\n");
	int n = BIG / 64;                                   /* one jump per 64 byte line, full cycle */
	for (int i = 0; i < n; i++) big[0][i * 8] = ((i * 5u + 2731u) % n) * 8;
	go(); uint64_t e = chase(3000); done("chase3000", e != 1);
	go(); e = rd(big[1], BIG / 16); done("read512K", e == 0);
	go(); cp(big[1], big[0], BIG / 32); done("copy256K", 1);
#endif
	puts_("end\n"); return 0;
}
