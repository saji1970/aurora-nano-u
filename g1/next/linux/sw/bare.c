/* The engine on the BOOM chip without Linux: the pictures of test.bin, scores against TensorFlow Lite. */
#include "plat.h"
#include "netfile.h"
#include "shrink.h"
#define R32(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define NPU2 0x43040000ul
#define PLIC 0x0C000000ul
extern const char test_bin[]; static uint64_t work[(2 << 20) / 8] __attribute__((aligned(4096))); static uint16_t small[96 * 96];
static void puts_(const char *s) { while (*s) plat_putc(*s++); }
static void num(int64_t v) { char b[24]; int n = 0; if (v < 0) { plat_putc('-'); v = -v; } do b[n++] = '0' + v % 10; while (v /= 10); while (n) plat_putc(b[--n]); }
static inline uint64_t cyc(void) { uint64_t v; asm volatile("csrr %0, mcycle" : "=r"(v)); return v; }
int bench_main(void) {
	const uint32_t *t = (void *)test_bin; const struct netfile *n = (void *)(test_bin + 4096); const uint64_t *im = (void *)(n + 1); int fails = 0;
	puts_("NPU2 id "); num(R32(NPU2 + 0x14) == 0x4E505532); puts_("\n");
	for (uint32_t i = 0; i < n->image_bytes / 8; i++) work[i] = im[i];
	for (uint32_t i = 0; work[i] & 15; i += 8) work[i + 4] += (uintptr_t)work;
	R32(PLIC + 4 * 1) = 1; R32(PLIC + 0x2000) = 1u << 1; R32(PLIC + 0x200000) = 0;
	for (uint32_t p = 0; p < 2; p++) {
		const int32_t *want = (void *)&t[2 + 2 * p]; uint64_t t0 = cyc();
		shrink_96((void *)(test_bin + t[1] + p * 320 * 240 * 2), small); uint64_t t1 = cyc();
		for (int i = 0; i < 96 * 96 / 4; i++) work[n->in_offset / 8 + i] = ((uint64_t *)small)[i];
		work[n->out_offset / 8] = 0; asm volatile("fence");
		R32(NPU2 + 8) = (uintptr_t)work; R32(NPU2) = 3;
		uint32_t irq = 0; uint64_t s = cyc(), mip = 0;
		while (!(mip & 1 << 11) && cyc() - s < 1000000) asm volatile("csrr %0, mip" : "=r"(mip));
		irq = R32(PLIC + 0x200004); R32(NPU2) = 0; R32(PLIC + 0x200004) = irq;
		uint64_t o = ((volatile uint64_t *)work)[n->out_offset / 8]; int no = (int8_t)o, yes = (int8_t)(o >> 8), ok = irq == 1 && no == want[0] && yes == want[1];
		fails += !ok; num(no); puts_(" "); num(yes); puts_(ok ? " same as TensorFlow Lite, clocks " : " WRONG, clocks "); num(R32(NPU2 + 12)); puts_(" status "); num(R32(NPU2 + 4)); puts_(" irq "); num(irq); puts_(" shrink "); num(t1 - t0); puts_("\n");
	}
	puts_(fails ? "RESULT FAIL\n" : "RESULT PASS\n"); return fails;
}
