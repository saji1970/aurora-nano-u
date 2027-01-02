/* Aurora G1 rev 1 self test: every block on the chip, without an OS. Ends by
 * writing 0x3333 (pass) or 0xFAnn (nn failures) to the system controller. */
#include "../emmc.h"
#include "../panel.h"
#include "../jpeg.h"

static int fails, checks;
static void puts_(const char *s) { while (*s) { if (*s == '\n') uart_putc(UART0, '\r'); uart_putc(UART0, *s++); } }
static void hex(uint64_t v) { for (int i = 60; i >= 0; i -= 4) uart_putc(UART0, "0123456789abcdef"[(v >> i) & 15]); }
static void eq(const char *what, uint64_t got, uint64_t want)
{
	checks++;
	if (got == want) return;
	fails++;
	puts_("  FAIL "); puts_(what); puts_(": got "); hex(got); puts_(" want "); hex(want); puts_("\n");
}
#define csrr(r) ({ uint64_t v; asm volatile("csrr %0, " #r : "=r"(v)); v; })
#define csrw(r, v) asm volatile("csrw " #r ", %0" :: "r"((uint64_t)(v)))
#define csrs(r, v) asm volatile("csrs " #r ", %0" :: "r"((uint64_t)(v)))
#define csrc(r, v) asm volatile("csrc " #r ", %0" :: "r"((uint64_t)(v)))
static uint64_t cycles(void) { return csrr(mcycle); }

/* ---------------------------------------------------------------- traps */
static volatile uint64_t t_cause, t_count, t_claim, irq_seen[16], gpio_seen;
uint64_t trap(uint64_t cause, uint64_t epc)
{
	t_cause = cause; t_count++;
	if (cause >> 63) {
		uint64_t n = cause & 63;
		if (n < 16) irq_seen[n]++;
		if (n == 7) *(volatile uint64_t *)(CLINT + 0x4000) = ~0ull;
		if (n == 3) R32(CLINT) = 0;
		if (n == 11) {
			t_claim = R32(PLIC + 0x200004);
			if (t_claim == 2) R32(NPU + 0xF08) = 0;                  /* drop the level at its source */
			if (t_claim == 6) R32(DISPLAY + 4) = 1;
			if (t_claim == 12) R32(IMAGE) = 0;
			if (t_claim == 11) R32(PANEL) &= ~3u;
			if (t_claim == 7) R32(CAMERA + 4) = 7;
			if (t_claim == 14) { gpio_seen = R32(GPIO + 0x40); R32(GPIO + 0x4C) = gpio_seen; R32(GPIO + 0x34) |= gpio_seen; }
			if (t_claim == 15) R32(SPI1 + 0x70) = 0;
			if (t_claim == 10) R32(EMMC + 0x1C) = 0;
			if (t_claim == 9) R32(USB + 0x14) = 1u << 31;            /* HcInterruptDisable, all */
			R32(PLIC + 0x200004) = t_claim;
		}
		return epc;
	}
	return epc + ((*(uint16_t *)epc & 3) == 3 ? 4 : 2);
}
static int wait_irq(int n, uint64_t before, uint64_t max)
{
	uint64_t t = cycles();
	while (irq_seen[n] == before) if (cycles() - t > max) return 0;
	return 1;
}

/* ---------------------------------------------------------------- CPU */
static volatile uint64_t vv;
static void t_cpu(void)
{
	volatile int64_t a = -7, b = 3, z = 0, mn = INT64_MIN, m1 = -1;
	eq("div", a / b, -2); eq("rem", a % b, -1);
	uint64_t q; asm volatile("div %0,%1,%2" : "=r"(q) : "r"(a), "r"(z)); eq("div by 0", q, ~0ull);
	asm volatile("div %0,%1,%2" : "=r"(q) : "r"(mn), "r"(m1)); eq("div overflow", q, INT64_MIN);
	asm volatile("mulhu %0,%1,%1" : "=r"(q) : "r"(~0ull)); eq("mulhu", q, 0xFFFFFFFFFFFFFFFEull);
	volatile double x = 2.0, y = 0.5; volatile float f = 3.0f;
	union { double d; uint64_t u; } r; union { float f; uint32_t u; } s;
	asm volatile("fsqrt.d %0,%1" : "=f"(r.d) : "f"(x)); eq("fsqrt.d", r.u, 0x3FF6A09E667F3BCDull);
	r.d = x * y + x / 3.0; eq("double", r.u, 0x3FFAAAAAAAAAAAAAull);
	s.f = f * f - 0.5f; eq("float", s.u, 0x41080000u);
	uint64_t n = t_count; asm volatile(".word 0x0000000b" ::: "memory"); eq("illegal taken", t_count, n + 1); eq("illegal cause", t_cause, 2);
	n = t_count; asm volatile("ecall"); eq("ecall", t_cause, 11); eq("ecall taken", t_count, n + 1);
}

#define AMO(op, w, p, v) ({ uint64_t o; asm volatile("amo" #op "." #w ".aqrl %0,%2,%1" : "=r"(o), "+A"(*(p)) : "r"((uint64_t)(v))); o; })
static uint64_t amo_mem[4] __attribute__((aligned(64)));
static void t_atomics(uint64_t *m)
{
	uint32_t *w = (uint32_t *)m;
	m[0] = 100;
	eq("amoadd old", AMO(add, d, m, 5), 100);          eq("amoadd", m[0], 105);
	eq("amoswap old", AMO(swap, d, m, 0xF0F0), 105);   eq("amoswap", m[0], 0xF0F0);
	AMO(and, d, m, 0xFF00);                            eq("amoand", m[0], 0xF000);
	AMO(or, d, m, 0x000F);                             eq("amoor", m[0], 0xF00F);
	AMO(xor, d, m, 0xFFFF);                            eq("amoxor", m[0], 0x0FF0);
	m[0] = -5; AMO(max, d, m, 3);                      eq("amomax", m[0], 3);
	m[0] = -5; AMO(min, d, m, 3);                      eq("amomin", m[0], -5);
	m[0] = -5; AMO(minu, d, m, 3);                     eq("amominu", m[0], 3);
	AMO(maxu, d, m, -9);                               eq("amomaxu", m[0], -9);
	m[1] = 0x1111111122222222ull;                      /* 32-bit atomics leave the other half alone */
	eq("amoadd.w hi old", AMO(add, w, &w[3], 0x7FFFFFFF), 0x11111111);
	eq("amoadd.w hi", m[1], 0x9111111022222222ull);
	eq("amomin.w old sext", AMO(min, w, &w[3], 0), 0xFFFFFFFF91111110ull);
	eq("amomin.w keeps", m[1], 0x9111111022222222ull);
	eq("amoswap.w lo", AMO(swap, w, &w[2], 0x33333333), 0x22222222); eq("amoswap.w", m[1], 0x9111111033333333ull);
	uint64_t o, f;
	m[2] = 41;
	asm volatile("lr.d %0,%2\n addi %0,%0,1\n sc.d %1,%0,%2" : "=&r"(o), "=&r"(f), "+A"(m[2])); eq("sc ok", f, 0); eq("lr/sc", m[2], 42);
	asm volatile("sc.d %0,%2,%1" : "=&r"(f), "+A"(m[2]) : "r"(7ull)); eq("sc without lr fails", f, 1); eq("sc no write", m[2], 42);
	asm volatile("lr.d %0,%2\n sd zero,0(%3)\n sc.d %1,%0,%2" : "=&r"(o), "=&r"(f), "+A"(m[2]) : "r"(&m[2])); eq("store breaks lr/sc", f, 1);
}

static uint8_t big[96 * 1024] __attribute__((aligned(64)));
static void t_memory(void)
{
	/* three times the data cache, so lines are evicted and refilled */
	uint64_t *p = (uint64_t *)big; unsigned n = sizeof big / 8;
	for (unsigned i = 0; i < n; i++) p[i] = i * 0x9E3779B97F4A7C15ull;
	unsigned bad = 0;
	for (unsigned i = 0; i < n; i++) bad += p[i] != i * 0x9E3779B97F4A7C15ull;
	eq("DRAM pattern", bad, 0);
	for (unsigned i = 0; i < 64; i++) big[i] = i * 3;
	big[5] = 0xAA; *(uint16_t *)(big + 10) = 0xBEEF;
	eq("byte and half stores", *(uint64_t *)big, 0x1512AA0C09060300ull); eq("half", *(uint64_t *)(big + 8), 0x2D2A2724BEEF1B18ull);
	/* write-through cache: the uncached alias sees CPU stores after a fence */
	big[5] = 0x55; asm volatile("fence");
	eq("uncached alias", R8(UNCACHED(big + 5)), 0x55);
	eq("fast boot ROM read", R32(0x10000) != 0, 1);
}

static void dec(uint64_t v) { char b[21]; int n = 20; b[n] = 0; do b[--n] = '0' + v % 10; while (v /= 10); puts_(b + n); }
static void t_speed(void)
{
	/* not checked, for information: clocks for a 32 KB copy, cold caches */
	uint64_t t; volatile uint8_t *s = big, *d = big + 48 * 1024;
	t = cycles(); for (int i = 0; i < 32768; i++) d[i] = s[i];
	puts_("  32 KB copy, clocks: by byte "); dec(cycles() - t);
	volatile uint64_t *s8 = (void *)big, *d8 = (void *)(big + 48 * 1024);
	t = cycles(); for (int i = 0; i < 4096; i++) d8[i] = s8[i];
	puts_(", by 8 bytes "); dec(cycles() - t); puts_("\n");
}

static void t_irq(void)
{
	uint64_t b;
	R32(CLINT) = 0;
	csrs(mstatus, 8);
	b = irq_seen[3]; csrs(mie, 1 << 3); R32(CLINT) = 1; eq("software irq", wait_irq(3, b, 10000), 1); csrc(mie, 1 << 3);
	b = irq_seen[7]; *(volatile uint64_t *)(CLINT + 0x4000) = *(volatile uint64_t *)(CLINT + 0xBFF8) + 20;
	csrs(mie, 1 << 7); eq("timer irq", wait_irq(7, b, 100000), 1); csrc(mie, 1 << 7);
	/* PLIC context 1 raises the supervisor line, and only that; the console line must be done first */
	while (!(R8(UART0 + 5) & 0x40)) ;
	R32(PLIC + 4 * 1) = 1; R32(PLIC + 0x2080) = 1 << 1; R8(UART0 + 1) = 2;     /* UART "transmitter empty" */
	for (volatile int i = 0; i < 50; i++) ;
	eq("PLIC S context", (csrr(mip) >> 9) & 1, 1); eq("PLIC M context quiet", (csrr(mip) >> 11) & 1, 0);
	eq("PLIC S claim", R32(PLIC + 0x201004), 1); R8(UART0 + 1) = 0; R32(PLIC + 0x201004) = 1; R32(PLIC + 0x2080) = 0;
	csrs(mie, 1 << 11);
}
static void plic_on(int src) { R32(PLIC + 4 * src) = 3; R32(PLIC + 0x2000) |= 1u << src; }

static int8_t W[32][32], X[32];
static void t_npu(void)
{
	uint32_t s = 1; int bad = 0;
	for (int i = 0; i < 32; i++) { for (int j = 0; j < 32; j++) { s = s * 1103515245 + 12345; W[i][j] = s >> 16; } X[i] = s >> 20; }
	eq("NPU id", R32(NPU + 0xF0C) >> 24, 0xA5);
	for (int i = 0; i < 1024; i += 4) R32(NPU + i) = *(uint32_t *)((uint8_t *)W + i);
	for (int i = 0; i < 32; i += 4) R32(NPU + 0x800 + i) = *(uint32_t *)((uint8_t *)X + i);
	plic_on(2);
	uint64_t b = irq_seen[11];
	R32(NPU + 0xF04) = 0; R32(NPU + 0xF00) = 1 | 32 << 8 | 4 << 16;
	R32(NPU + 0xF08) = 1;                    /* while it runs, as the Linux driver does */
	eq("NPU irq", wait_irq(11, b, 20000), 1); eq("NPU irq source", t_claim, 2);
	for (int i = 0; i < 32; i++) {
		int32_t y = 0; for (int j = 0; j < 32; j++) y += W[i][j] * X[j];
		bad += (int32_t)R32(NPU + 0xD00 + 4 * i) != y;
	}
	eq("NPU matrix x vector", bad, 0);
}

static void t_camera(void)
{
	/* one camera frame straight into RAM */
	uintptr_t fb = 0x82000000ul;
	uint64_t *u = (uint64_t *)UNCACHED(fb);
	for (int i = 0; i < 320 * 240 / 4; i++) u[i] = 0;
	eq("camera id", R32(CAMERA + 0x1C), 0x43414D31);
	plic_on(7);
	uint64_t b = irq_seen[11];
	R32(CAMERA + 0x0C) = 320 * 240 * 2; R32(CAMERA) = 7; R32(CAMERA + 0x08) = fb;
	eq("camera irq", wait_irq(11, b, 12000000), 1); eq("camera irq source", t_claim, 7);
	eq("camera bytes", R32(CAMERA + 0x14), 320 * 240 * 2); eq("camera lines", R32(CAMERA + 0x18), 240);
	eq("camera buffer", R32(CAMERA + 0x10), fb);
	uint16_t *px = (uint16_t *)UNCACHED(fb);
	eq("sky pixel", px[5 * 320 + 200], (122 >> 3) << 11 | (162 >> 2) << 5 | 215 >> 3);
	eq("road pixel", px[239 * 320 + 319], (102 >> 3) << 11 | (102 >> 2) << 5 | 102 >> 3);
	R32(CAMERA) = 0;
}

/* Parallel display, 640 x 400 at 60 Hz: the pins change over, and no pixel comes late while camera and
 * CPU use the RAM too. tools/rgb_check.py compares the picture that arrived at the pins. */
static void t_parallel(void)
{
	uint64_t *fb = (uint64_t *)UNCACHED(0x82400000ul), b, t; unsigned n = 0;
	eq("parallel display id", R32(DISPLAY + 0x28), 0x44535032);
	for (int y = 0; y < 400; y++) for (int x = 0; x < 640; x += 4) {
		uint64_t w = 0;
		for (int k = 3; k >= 0; k--) w = w << 16 | (((x + k) * 73 + y * 1579) & 0xFFFF);
		*fb++ = w;
	}
	asm volatile("fence");
	R32(DISPLAY + 0x08) = 0x82400000; R32(DISPLAY + 0x0C) = 1280;
	R32(DISPLAY + 0x10) = 16 << 16 | 640; R32(DISPLAY + 0x14) = 48 << 16 | 96;
	R32(DISPLAY + 0x18) = 10 << 16 | 400; R32(DISPLAY + 0x1C) = 88 << 16 | 2;
	R32(DISPLAY + 0x20) = 1; R32(DISPLAY + 0x04) = 3;
	R32(CAMERA + 0x0C) = 320 * 240 * 2; R32(CAMERA) = 5; R32(CAMERA + 0x08) = 0x82000000;
	plic_on(6); b = irq_seen[11];
	R32(DISPLAY) = 0x85; t = cycles();
	eq("vblank irq", wait_irq(11, b, 1000000), 1); eq("vblank source", t_claim, 6);
	while (R32(DISPLAY + 0x24) < 3 && cycles() - t < 3000000) for (int i = 0; i < 8192; i += 64) { big[i]++; n++; }
	eq("frames shown", R32(DISPLAY + 0x24) >= 3, 1);
	eq("no pixel late", R32(DISPLAY + 4) & 2, 0);
	R32(DISPLAY) = 0; R32(CAMERA) = 0; (void)n;
}

/* RAM chips at pin level: identities, and a word at both ends of each die. */
static void t_ram(void)
{
	if (R32(RAMCTL + 8) != 0x48524D31) return;            /* not in the fast model */
	puts_("RAM chips\n");
	eq("RAM ready, no missing answer", R32(RAMCTL), 1);
	eq("RAM chips", R32(RAMCTL + 4), 0x0F860F86);
	volatile uint64_t *m = (uint64_t *)UNCACHED(DRAM);
	unsigned bad = 0; uint64_t keep[8];
	static const uint32_t at[8] = { 0x1FFFFF8, 0x2000000, 0x3FFFFF8, 0x4000000, 0x5FFFFF8, 0x6000000, 0x7FFFFF8, 0x7FFFFF0 };
	for (int i = 0; i < 8; i++) { keep[i] = m[at[i] / 8]; m[at[i] / 8] = ~(uint64_t)at[i] * 0x100000001ull; }
	for (int i = 0; i < 8; i++) bad += m[at[i] / 8] != ~(uint64_t)at[i] * 0x100000001ull;
	for (int i = 0; i < 8; i++) m[at[i] / 8] = keep[i];
	eq("RAM across dies and chips", bad, 0);
	/* one byte at a time through the byte mask */
	volatile uint8_t *b = (uint8_t *)UNCACHED(0x82400000ul);
	*(volatile uint64_t *)b = 0; for (int i = 0; i < 8; i++) b[7 - i] = 0x11 * (i + 1);
	eq("RAM byte mask", *(volatile uint64_t *)b, 0x1122334455667788ull);
}

/* Projector: identity, a picture over one line and one over four, while the CPU uses the RAM. */
static void t_panel(void)
{
	uint16_t *px = (uint16_t *)UNCACHED(0x82400000ul);
	eq("panel port id", R32(PANEL + 0x24), 0x504E4C32);
	eq("projector identity", panel_init(0x82400000u), 0x4010);
	for (int x = 0; x < 640; x += 4) {                /* 16 bars; the upper half in green, the lower in red */
		uint64_t g = x / 40, hi = (g << 2 | g >> 2) << 5, lo = (g << 1 | g >> 3) << 11;
		for (int y = 0; y < 480; y++) *(uint64_t *)&px[y * 640 + x] = (y < 240 ? hi : lo) * 0x0001000100010001ull;
	}
	asm volatile("fence");
	plic_on(11);
	for (int quad = 0; quad < 2; quad++) {
		uint64_t b = irq_seen[11], t = cycles();
		panel_show(0x82400000u, quad ? 480 : 32, quad, 1);
		if (quad) for (int i = 0; i < 8192; i += 64) big[i]++;
		eq("panel irq", wait_irq(11, b, 8000000), 1); eq("panel irq source", t_claim, 11);
		puts_(quad ? "  picture on four lines, clocks " : "  32 rows on one line, clocks "); dec(cycles() - t); puts_("\n");
		panel_us(PANEL_REST);
	}
	eq("pictures sent", R32(PANEL + 0x20), 3);         /* with the black one at start */
}

/* The scanner's port: the stand-in for a fingerprint reader gives its identity and a picture. */
static uint8_t spi1(uint8_t b)
{
	uint32_t v;
	R32(SPI1 + 0x48) = b;
	while ((v = R32(SPI1 + 0x4C)) & 0x80000000u) ;
	return v;
}
static void t_scanner(void)
{
	const uint32_t INT = 1u << 28;
	unsigned bad = 0, n = 0; uint64_t t;
	R32(SPI1) = 1; R32(SPI1 + 4) = 0; R32(SPI1 + 0x40) = 8u << 16;      /* 12 MHz, mode 0 */
	R32(SPI1 + 0x18) = 2; spi1(0); eq("scanner identity", spi1(0), 0xA5); R32(SPI1 + 0x18) = 0;
	eq("scanner quiet", R32(GPIO + 0x50) & INT, 0);
	plic_on(14); R32(GPIO + 0x38) = 0; R32(GPIO + 0x3C) = INT; R32(GPIO + 0x34) = 0; R32(GPIO + 0x30) = INT;
	uint64_t b = irq_seen[11];
	R32(SPI1 + 0x18) = 2; spi1(0x81); spi1(1); R32(SPI1 + 0x18) = 0;
	eq("scanner irq", wait_irq(11, b, 100000), 1); eq("scanner irq pin", gpio_seen, INT); R32(GPIO + 0x30) = 0;
	/* the picture by the port's own interrupt level: eight bytes at a time */
	R32(SPI1 + 0x18) = 2; spi1(2); t = cycles();
	for (unsigned i = 0; i < 4096; i += 8) {
		for (int k = 0; k < 8; k++) R32(SPI1 + 0x48) = 0;
		for (int k = 0; k < 8; k++, n++) {
			uint32_t v; while ((v = R32(SPI1 + 0x4C)) & 0x80000000u) ;
			bad += v != (((n % 64) * (n % 64) + (n / 64) * (n / 64)) / 8 & 255);
		}
	}
	R32(SPI1 + 0x18) = 0; eq("scanner picture", bad, 0);
	puts_("  64 x 64 picture, clocks "); dec(cycles() - t); puts_("\n");
	plic_on(15); R32(SPI1 + 0x50) = 1; b = irq_seen[11]; R32(SPI1 + 0x70) = 1;
	eq("scanner port irq", wait_irq(11, b, 1000), 1); eq("scanner port irq source", t_claim, 15);
}

static void t_modem(void)
{
	char buf[32]; int n = 0;
	uart_init(UART1, 115200);
	for (const char *p = "ATE0\rAT\r"; *p; p++) uart_putc(UART1, *p);
	uint64_t t = cycles();
	while (cycles() - t < 300000 && n < 31) if (R8(UART1 + 5) & 1) buf[n++] = R8(UART1);
	buf[n] = 0;
	int ok = 0; for (int i = 0; i + 1 < n; i++) ok += buf[i] == 'O' && buf[i + 1] == 'K';
	eq("modem answers OK twice", ok, 2);
}

/* Pins with direction and interrupts, and the modem port's flow control. The simulated board
 * connects GPIO30 to the modem port's CTS and its RTS to GPIO29. */
static void i2c_pin(int pin, int level)
{
	uint32_t d = R32(GPIO + 4);
	R32(GPIO + 4) = level ? d & ~(1u << pin) : d | 1u << pin;
	for (volatile int i = 0; i < 20; i++) ;
}
/* -1 = start, -3 = stop, -2 = read a byte without acknowledge, else write one; returns the byte or the answer bit */
static int i2c_byte(int v)
{
	const int SCL = 23, SDA = 24; int in = 0;
	if (v == -1) { i2c_pin(SDA, 1); i2c_pin(SCL, 1); i2c_pin(SDA, 0); i2c_pin(SCL, 0); return 0; }
	if (v == -3) { i2c_pin(SDA, 0); i2c_pin(SCL, 1); i2c_pin(SDA, 1); return 0; }
	for (int i = 8; i >= 0; i--) {
		i2c_pin(SDA, v == -2 || i == 0 || (v >> (i - 1) & 1)); i2c_pin(SCL, 1);
		in = in << 1 | (R32(GPIO + 0x50) >> SDA & 1); i2c_pin(SCL, 0);
	}
	return v == -2 ? in >> 1 : in & 1;
}
static void t_gpio(void)
{
	const uint32_t P = 1u << 25, Q = 1u << 28, CTS = 1u << 30, RTS = 1u << 29, OUT0 = 0x000FE000;
	uint64_t b; char c = 0; int n = 0;
	eq("gpio outputs at reset", R32(GPIO + 4), OUT0); eq("gpio low at reset", R32(GPIO), 0);
	R32(GPIO) = P | Q; for (volatile int i = 0; i < 5; i++) ;
	eq("gpio input stays an input", R32(GPIO + 0x50) & (P | Q), 0);
	R32(GPIO + 4) = OUT0 | P; for (volatile int i = 0; i < 5; i++) ;
	eq("gpio output reads back", R32(GPIO + 0x50) & (P | Q), P);
	/* falling edge on P, then a high level on Q; each masks itself in the handler */
	plic_on(14);
	R32(GPIO + 0x38) = P; R32(GPIO + 0x3C) = Q; R32(GPIO + 0x34) = 0; R32(GPIO + 0x30) = P;
	b = irq_seen[11]; eq("gpio quiet", wait_irq(11, b, 300), 0);
	R32(GPIO) = Q; eq("gpio edge irq", wait_irq(11, b, 1000), 1); eq("gpio irq source", t_claim, 14); eq("gpio irq pin", gpio_seen, P);
	eq("gpio edge cleared", R32(GPIO + 0x44), 0);
	b = irq_seen[11]; R32(GPIO + 0x30) = P | Q; R32(GPIO + 4) = OUT0 | P | Q;
	eq("gpio level irq", wait_irq(11, b, 1000), 1); eq("gpio irq pin", gpio_seen, Q);
	R32(GPIO + 0x30) = 0;
	/* a debounced pin ignores a short pulse: 2^18 clocks are 5 ms */
	R32(GPIO + 0x48) = P; R32(GPIO) = 0; b = cycles(); while (cycles() - b < 600000) ;
	eq("debounced low", R32(GPIO + 0x50) & P, 0);
	R32(GPIO) = P; b = cycles(); while (cycles() - b < 2000) n += (R32(GPIO + 0x50) & P) != 0;
	eq("short pulse ignored", n, 0);
	b = cycles(); while (cycles() - b < 600000) ;
	eq("debounced high", (R32(GPIO + 0x50) & P) != 0, 1); R32(GPIO + 0x48) = 0;
	/* the motion sensor on the I2C bus, driven by hand, open drain: a pin is an output only to pull low */
	R32(GPIO) = 0; i2c_byte(-1); eq("i2c address answered", i2c_byte(0x6A << 1), 0); eq("i2c register answered", i2c_byte(0x0F), 0);
	i2c_byte(-1); eq("i2c read answered", i2c_byte(0x6A << 1 | 1), 0); eq("motion sensor identity", i2c_byte(-2), 0x70);
	i2c_byte(-3); i2c_byte(-1); eq("i2c nobody there", i2c_byte(0x22 << 1), 1); i2c_byte(-3);
	/* flow control */
	R32(GPIO + 4) = OUT0 | CTS; R32(GPIO) = CTS;
	uart_init(UART1, 115200); eq("RTS off", (R32(GPIO + 0x50) & RTS) != 0, 1);
	R8(UART1 + 4) = 0x22; for (volatile int i = 0; i < 5; i++) ;
	eq("RTS on", R32(GPIO + 0x50) & RTS, 0); eq("CTS off", R8(UART1 + 6) & 0x10, 0);
	for (const char *p = "ATE1\r"; *p; p++) R8(UART1) = *p;
	b = cycles(); while (cycles() - b < 100000) ;
	eq("held back by CTS", R8(UART1 + 5) & 0x60, 0);
	R32(GPIO) = 0; b = cycles(); while (cycles() - b < 100000) ;
	eq("sent after CTS", R8(UART1 + 5) & 0x60, 0x60); eq("CTS on", R8(UART1 + 6) & 0x10, 0x10);
	while (R8(UART1 + 5) & 1) c = R8(UART1);
	(void)c; R8(UART1 + 4) = 0; R32(GPIO + 4) = OUT0;
}

/* Built-in storage: write and read back blocks, 1 and 8 data lines, both polled and by interrupt. */
static void t_emmc(void)
{
	const uint32_t a = 0x82300000u, b = 0x82310000u;
	volatile uint64_t *pa = (uint64_t *)UNCACHED(a), *pb = (uint64_t *)UNCACHED(b);
	unsigned bad = 0, n = 5 * 64;
	eq("eMMC id", R32(EMMC + 0x34), 0x454D4331);
	eq("eMMC start", emmc_init(), 0);
	for (unsigned i = 0; i < n; i++) { pa[i] = (i + 1) * 0x9E3779B97F4A7C15ull; pb[i] = 0; }
	asm volatile("fence");
	eq("eMMC write", emmc_blocks(1, 100, 5, a), 0);
	eq("eMMC read", emmc_blocks(0, 100, 5, b), 0);
	for (unsigned i = 0; i < n; i++) bad += pb[i] != pa[i];
	eq("eMMC data", bad, 0);
	R32(EMMC + 0x04) = 0; eq("one line", emmc_cmd(6 | E_R1 | E_BUSY, 0x03B70000), 0);
	for (unsigned i = 0; i < 128; i++) pb[i] = 0;
	eq("eMMC write, one line", emmc_blocks(1, 200, 1, a + 512), 0);
	eq("eMMC read, one line", emmc_blocks(0, 200, 1, b), 0);
	for (unsigned i = 0; i < 64; i++) bad += pb[i] != pa[64 + i];
	eq("eMMC data, one line", bad, 0);
	eq("no answer is noticed", emmc_cmd(55 | E_R1, 0), 4);
	plic_on(10);
	uint64_t q = irq_seen[11];
	R32(EMMC + 0x18) = 0x3F; R32(EMMC + 0x1C) = 1; R32(EMMC + 0x08) = 1u << 16; R32(EMMC + 0x0C) = 13 | E_R1;
	eq("eMMC irq", wait_irq(11, q, 100000), 1); eq("eMMC irq source", t_claim, 10);
	eq("eMMC status", R32(EMMC + 0x20) >> 8 & 0x1F, 4 << 1 | 1);
}

/* USB: one control transfer through the OHCI host, "who are you", to the modem. */
static int usb_wait(uint32_t reg, uint32_t mask, uint32_t want, uint64_t max)
{
	uint64_t t = cycles();
	while ((R32(USB + reg) & mask) != want) if (cycles() - t > max) return 0;
	return 1;
}
static void t_usb(void)
{
	const uint32_t base = 0x82200000u;                                /* structures, seen by the CPU uncached */
	volatile uint32_t *m = (volatile uint32_t *)UNCACHED(base);
	for (int i = 0; i < 256; i++) m[i] = 0;
	eq("OHCI revision", R32(USB) & 0xFF, 0x10);
	R32(USB + 0x08) = 1; eq("OHCI reset", usb_wait(0x08, 1, 0, 10000), 1);
	R32(USB + 0x18) = base;                                           /* HCCA, 256 bytes */
	R32(USB + 0x34) = 0x27782EDF; R32(USB + 0x40) = 0x2A2F;           /* 1 ms frames */
	R32(USB + 0x50) = 1 << 16;                                        /* port power */
	R32(USB + 0x04) = 2 << 6;                                         /* operational */
	eq("modem on the port", usb_wait(0x54, 1, 1, 5000000), 1);
	R32(USB + 0x54) = 1 << 4; eq("port reset", usb_wait(0x54, 1 << 20, 1 << 20, 5000000), 1);
	eq("port enabled, full speed", R32(USB + 0x54) & 0x202, 2);

	/* words: 64 endpoint, 68.. three transfer descriptors, 84 setup, 88 data */
	uint32_t ed = base + 256, td = base + 272, set = base + 336, dat = base + 352;
	m[84] = 0x01000680; m[85] = 18 << 16;                             /* GET_DESCRIPTOR, device, 18 bytes */
	m[68] = 0xF2E00000; m[69] = set; m[70] = td + 16; m[71] = set + 7;    /* SETUP, DATA0 */
	m[72] = 0xF3F00000; m[73] = dat; m[74] = td + 32; m[75] = dat + 17;   /* IN, DATA1 */
	m[76] = 0xF3080000; m[77] = 0;   m[78] = td + 48; m[79] = 0;          /* OUT, DATA1, status; interrupt */
	m[65] = td + 48; m[66] = td; m[67] = 0; m[64] = 64 << 16;             /* address 0, endpoint 0 */
	asm volatile("fence");
	plic_on(9);
	uint64_t b = irq_seen[11];
	R32(USB + 0x0C) = ~0u; R32(USB + 0x10) = 1u << 31 | 2;            /* interrupt on "done" */
	R32(USB + 0x20) = ed; R32(USB + 0x04) = 2 << 6 | 1 << 4; R32(USB + 0x08) = 2;
	eq("USB irq", wait_irq(11, b, 1000000), 1); eq("USB irq source", t_claim, 9);
	eq("USB transfer done, no error", (m[68] | m[72] | m[76]) >> 28, 0);
	eq("USB device descriptor", m[88], 0x01100112); eq("USB modem id", m[90], 0x00011209);

	/* how fast is it really: 16 KB to the modem's data endpoint, in 64-byte packets */
	m[65] = td + 32; m[66] = td; m[67] = 0; m[64] = 64 << 16 | 1 << 11 | 2 << 7;
	m[68] = 0xF2E00000; m[69] = 0x82210000; m[70] = td + 16; m[71] = 0x82211FFF;    /* 8192 bytes, DATA0 */
	m[72] = 0xF0E00000; m[73] = 0x82212000; m[74] = td + 32; m[75] = 0x82213FFE;    /* 8191 bytes, toggle carried */
	asm volatile("fence");
	R32(USB + 0x04) = 2 << 6;
	R32(USB + 0x0C) = ~0u; R32(USB + 0x28) = ed; R32(USB + 0x04) = 2 << 6 | 1 << 5;
	uint64_t t = cycles(); R32(USB + 0x08) = 4;
	while ((m[66] & ~15u) != td + 32 && cycles() - t < 3000000) ;     /* the list is empty */
	t = cycles() - t;
	eq("USB bulk, no error", (m[68] | m[72]) >> 28, 0);
	puts_("  to the modem, kbit/s "); dec(16383ull * 8 * (CPU_HZ / 1000) / t); puts_("\n");
	R32(USB + 0x04) = 0;
}

/* Image block: a 128 x 96 picture shrunk to half as JPEG and to a quarter as RGB565.
 * The expected values come from the stand-alone test, whose output Pillow has read. */
static uint32_t fnv(volatile uint8_t *p, unsigned n) { uint32_t h = 0x811C9DC5; while (n--) h = (h ^ *p++) * 0x01000193; return h; }
static void t_image(void)
{
	const uint32_t a = 0x82500000u, d = 0x82510000u;
	uint16_t *px = (uint16_t *)UNCACHED(a);
	for (uint32_t y = 0; y < 96; y++) for (uint32_t x = 0; x < 128; x++)
		px[y * 128 + x] = (((x * x >> 4) + y * 3) & 31) << 11 | ((x + y * y / 8) & 63) << 5 | (x * y >> 5 & 31);
	asm volatile("fence");
	eq("image block id", R32(IMAGE + 0x20), 0x494D4731);
	for (int i = 0; i < 128; i++) R32(IMAGE + 0x200 + 4 * i) = jpeg_recip(jpeg_step(i / 64, i % 64, 85));
	plic_on(12);
	uint64_t b = irq_seen[11];
	R32(IMAGE + 0x08) = a; R32(IMAGE + 0x0C) = 256; R32(IMAGE + 0x10) = 96 << 16 | 128;
	R32(IMAGE + 0x14) = d; R32(IMAGE + 0x18) = 0x10000;
	uint64_t t = cycles();
	R32(IMAGE) = 1 << 4 | 4 | 2 | 1;
	eq("image irq", wait_irq(11, b, 1000000), 1); eq("image irq source", t_claim, 12);
	t = cycles() - t; puts_("  JPEG, clocks "); dec(t); puts_("\n");
	eq("JPEG status", R32(IMAGE + 4), 2); eq("JPEG length", R32(IMAGE + 0x1C), 1813);
	eq("JPEG data", fnv((uint8_t *)UNCACHED(d), 1813), 0x9D346251);
	R32(IMAGE + 0x18) = 64;
	b = irq_seen[11]; R32(IMAGE) = 2 << 4 | 2 | 1;
	eq("shrink irq", wait_irq(11, b, 1000000), 1);
	eq("shrunk picture", fnv((uint8_t *)UNCACHED(d), 1536), 0x832AAD86);
}

/* ------------------------------------------------------- virtual memory */
/* Sv39 with three levels of tables, as Linux uses it. 100 pages do not fit into the 16 entries of the data
 * TLB, so the shared TLB behind it and the page table walker have to work as well. */
static uint64_t pt2[512] __attribute__((aligned(4096))), pt1[512] __attribute__((aligned(4096))), pt0[512] __attribute__((aligned(4096)));
#define VA(page) (0x40000000ul + (page) * 4096ul)
#define PA(page) (0x82200000ul + ((page) * 37 % 101) * 4096ul)
#define MPRV (1ul << 17)
/* one access with the translation of supervisor mode; nothing else may touch memory meanwhile */
static uint64_t vload(uint64_t va) { uint64_t v; asm volatile("csrs mstatus, %2; ld %0, 0(%1); csrc mstatus, %2" : "=&r"(v) : "r"(va), "r"(MPRV) : "memory"); return v; }
static void vstore(uint64_t va, uint64_t v) { asm volatile("csrs mstatus, %2; sd %0, 0(%1); csrc mstatus, %2" :: "r"(v), "r"(va), "r"(MPRV) : "memory"); }
static void t_mmu(void)
{
	extern char super_code[];
	uint64_t bad = 0, mie = csrr(mstatus) & 8, code = (uint64_t)super_code, r, old, n;
	csrc(mstatus, 8 | 3ul << 11); csrs(mstatus, 1ul << 11);         /* no interrupts; previous mode = supervisor */
	csrw(pmpaddr0, ~0ull >> 10); csrw(pmpcfg0, 0x1F);
	pt2[1] = (uint64_t)pt1 >> 12 << 10 | 1; pt1[0] = (uint64_t)pt0 >> 12 << 10 | 1;
	for (int i = 0; i < 100; i++) pt0[i] = PA(i) >> 12 << 10 | 0xC7;  /* valid, readable, writable, accessed, dirty */
	pt0[200] = code >> 12 << 10 | 0x4B;                               /* valid, readable, executable, accessed */
	csrw(satp, 8ull << 60 | (uint64_t)pt2 >> 12); asm volatile("sfence.vma");
	for (int i = 0; i < 100; i++) vstore(VA(i) + 8 * i, 0x1234567800000000ull + i);
	for (int i = 0; i < 100; i++) bad += *(volatile uint64_t *)(PA(i) + 8 * i) != 0x1234567800000000ull + i;
	eq("pages written", bad, 0); bad = 0;
	for (int k = 0; k < 2; k++) for (int i = 99; i >= 0; i--) bad += vload(VA(i) + 8 * i) != 0x1234567800000000ull + i;
	eq("pages read", bad, 0);
	*(volatile uint64_t *)(PA(100)) = 0xABCD; pt0[0] = PA(100) >> 12 << 10 | 0xC7; asm volatile("sfence.vma");
	eq("page moved", vload(VA(0)), 0xABCD);
	/* a few instructions in supervisor mode, fetched through the instruction TLB */
	asm volatile("csrr %1, mtvec; la %0, 1f; csrw mtvec, %0; csrw mepc, %2; mv a0, %3; mret\n"
	             ".balign 4096\n.globl super_code\nsuper_code: ld a1, 0(a0); addi a0, a1, 1; ecall\n"
	             ".balign 4\n1: csrw mtvec, %1; mv %0, a0" : "=&r"(r), "=&r"(old) : "r"(VA(200)), "r"(VA(0)) : "a0", "a1", "memory");
	eq("supervisor code", r, 0xABCE); eq("came back with", csrr(mcause), 9);
	csrc(mstatus, 3ul << 11); csrs(mstatus, 1ul << 11);
	n = t_count; asm volatile(".option push\n.option norvc\ncsrs mstatus, %1\nld t0, 0(%0)\n.option pop" :: "r"(VA(300)), "r"(MPRV) : "t0", "memory");
	csrc(mstatus, MPRV);
	eq("missing page", t_count - n, 1); eq("its cause", t_cause, 13); eq("its address", csrr(mtval), VA(300));
	csrw(satp, 0); asm volatile("sfence.vma"); csrs(mstatus, mie);
}

// The simulation of the finished gates is a hundred times slower, so there the tests run
// in four parts next to each other: make build/tests-1.bin (2, 4, 8)
#ifndef PARTS
#define PARTS 15
#endif
int main(void)
{
	puts_("G1 rev 1 self test\n");
	if (PARTS & 1) {
	eq("misa RV64GC", (csrr(misa) & 0x800000000014112Dull), 0x800000000014112Dull);
	puts_("cpu\n");      t_cpu();
	puts_("atomics, cached\n");   t_atomics(amo_mem);
	puts_("atomics, uncached\n"); asm volatile("fence"); t_atomics((uint64_t *)UNCACHED(0x82100000ul));
	puts_("memory\n");   t_memory();
	t_speed();
	t_ram();
	}
	puts_("interrupts\n"); t_irq();
	if (PARTS & 1) {
	puts_("npu\n");      t_npu();
	}
	if (PARTS & 2) {
	puts_("modem port\n"); t_modem();
	puts_("pins\n"); t_gpio();
	puts_("built-in storage\n"); t_emmc();
	puts_("image block\n"); t_image();
	puts_("projector\n"); t_panel();
	puts_("scanner port\n"); t_scanner();
	puts_("camera\n"); t_camera();
	puts_("parallel display\n"); t_parallel();
	}
	if (PARTS & 4) { puts_("usb\n"); t_usb(); }
	if (PARTS & 8) { puts_("virtual memory\n"); t_mmu(); }
	puts_(fails ? "RESULT: FAIL\n" : "RESULT: PASS\n");
	puts_("checks "); hex(checks); puts_("\n");
	R32(SYSCON) = fails ? 0xFA00 | (fails & 0xFF) : 0x3333;
	for (;;) ;
}
