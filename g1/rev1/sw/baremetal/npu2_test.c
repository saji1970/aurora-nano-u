/* NPU2 inside the full chip, without an OS: camera pictures from test.bin
 * (tools/person_net.py, loaded at 0x82000000) through the person detector, all
 * scores against TensorFlow Lite. Checks the bus, the memory port, the interrupt and
 * that a CPU sees results written by the engine.
 * -DSCREEN: meanwhile a parallel display of 640 x 400 at 60 Hz, to see what it costs. */
#include "../g1r1.h"
#include "../netfile.h"
#define NPU2  0x43040000ul
#define TEST  0x82000000ul
#define WORK  0xC3000000ul			/* uncached */
#define csrr(r) ({ uint64_t v; asm volatile("csrr %0, " #r : "=r"(v)); v; })

static void puts_(const char *s) { while (*s) { if (*s == '\n') uart_putc(UART0, '\r'); uart_putc(UART0, *s++); } }
static void num(int64_t v)
{
	char b[24]; int n = 0;
	if (v < 0) { uart_putc(UART0, '-'); v = -v; }
	do b[n++] = '0' + v % 10; while (v /= 10);
	while (n) uart_putc(UART0, b[--n]);
}
static volatile unsigned irqs, wrong_irq;
uint64_t trap(uint64_t cause, uint64_t epc)
{
	if (cause != (1ull << 63 | 11)) { puts_("trap\n"); R32(SYSCON) = 0xFA01; for (;;) ; }
	uint32_t n = R32(PLIC + 0x200004);
	if (n == 13) { irqs++; R32(NPU2) = 0; } else wrong_irq++;
	R32(PLIC + 0x200004) = n;
	return epc;
}

int main(void)
{
	const uint32_t *t = (void *)TEST;
	const struct netfile *n = (void *)(TEST + 4096);
	const uint64_t *image = (void *)(n + 1);
	volatile uint64_t *w = (void *)WORK;
	uint32_t cells = n->out_bytes / 8;
	int fails = 0;

	uart_init(UART0, 115200);
	puts_("NPU2 id "); num(R32(NPU2 + 0x14) == 0x4E505532); puts_("\n");
	for (uint32_t i = 0; i < n->image_bytes / 8; i++) w[i] = image[i];
	for (uint32_t i = 0; ; i += 8) { if ((w[i] & 15) == 0) break; w[i + 4] += WORK; }
	R32(PLIC + 4 * 13) = 1; R32(PLIC + 0x2000) = 1u << 13; R32(PLIC + 0x200000) = 0;
	asm volatile("csrs mie, %0; csrsi mstatus, 8" :: "r"(1ul << 11));
#ifdef SCREEN
	/* 24 MHz pixels, 800 x 500 with the gaps */
	R32(DISPLAY + 0x08) = 0x84000000; R32(DISPLAY + 0x0C) = 1280;
	R32(DISPLAY + 0x10) = 16 << 16 | 640; R32(DISPLAY + 0x14) = 48 << 16 | 96;
	R32(DISPLAY + 0x18) = 10 << 16 | 400; R32(DISPLAY + 0x1C) = 88 << 16 | 2;
	R32(DISPLAY + 0x20) = 1; R32(DISPLAY) = 0x81;
#endif
	for (uint32_t p = 0; p < t[0]; p++) {
		const uint64_t *px = (void *)(TEST + t[1] + p * n->in_bytes);
		const int8_t *want = (void *)(TEST + t[2] + p * cells);
		int best = -128, wrong = 0;
		for (uint32_t i = 0; i < n->in_bytes / 8; i++) w[n->in_offset / 8 + i] = px[i];
		for (uint32_t i = 0; i < cells; i++) w[n->out_offset / 8 + i] = 0x5555;
		unsigned before = irqs;
		R32(NPU2 + 8) = WORK; R32(NPU2) = 3;
		for (uint64_t s = csrr(mcycle); irqs == before; ) if (csrr(mcycle) - s > 20000000) { puts_("no interrupt\n"); fails++; break; }
		for (uint32_t i = 0; i < cells; i++) {
			int v = (int8_t)w[n->out_offset / 8 + i];
			if (v > best) best = v;
			wrong += v != want[i];
		}
		fails += wrong || R32(NPU2 + 4) != 2;
		puts_(best >= n->threshold ? "person     " : "no person  "); num(best); puts_(", "); num(wrong); puts_(" of "); num(cells);
		puts_(" scores differ from TensorFlow Lite, "); num(R32(NPU2 + 0xC)); puts_(" clocks\n");
	}
#ifdef SCREEN
	puts_("screen: "); num(R32(DISPLAY + 0x24)); puts_(" frames, "); puts_(R32(DISPLAY + 4) & 2 ? "PIXELS MISSING\n" : "no pixel missing\n");
#endif
	fails += wrong_irq + (irqs != t[0]);
	puts_(fails ? "FAIL\n" : "PASS\n");
	R32(SYSCON) = fails ? 0xFA01 : 0x3333;
	for (;;) ;
}
