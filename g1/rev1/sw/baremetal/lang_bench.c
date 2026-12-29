/* The language model on the chip without an OS: clocks and answers. The model file is
 * loaded at 0x82000000 (make lang-test); the clocks include reading the words. */
#include "../g1r1.h"
#include "../os/lang.h"
#define csrr(r) ({ uint64_t v; asm volatile("csrr %0, " #r : "=r"(v)); v; })

void *memcpy(void *d, const void *s, size_t n) { char *a = d; const char *b = s; while (n--) *a++ = *b++; return d; }
void *memset(void *d, int c, size_t n) { char *a = d; while (n--) *a++ = c; return d; }
int memcmp(const void *x, const void *y, size_t n) { const uint8_t *a = x, *b = y; for (; n--; a++, b++) if (*a != *b) return *a - *b; return 0; }
size_t strlen(const char *s) { size_t n = 0; while (s[n]) n++; return n; }

static void putn(const char *s, long n) { while (n-- > 0) uart_putc(UART0, *s++); }
static void puts_(const char *s) { putn(s, strlen(s)); }
static void num(uint64_t v) { char b[24]; int n = 0; do b[n++] = '0' + v % 10; while (v /= 10); while (n) uart_putc(UART0, b[--n]); }
uint64_t trap(uint64_t cause, uint64_t epc) { puts_("trap "); num(cause); puts_(" at "); num(epc); puts_("\n"); R32(SYSCON) = 0xFA01; for (;;) ; }

int main(void)
{
	static const char *const line[] = { "grab a shot of this", "is somebody hiding behind the truck",
		"let headquarters know that the north gate is open and two people went inside" };
	struct lang r;

	uart_init(UART0, 115200);
	int e = lang_init((void *)0x82000000ul, *(volatile uint32_t *)0x81FFF000ul);
	if (e) { puts_("no model\nFAIL\n"); R32(SYSCON) = 0xFA01; }
	for (unsigned i = 0; !e && i < sizeof line / sizeof line[0]; i++) {
		uint64_t a = csrr(mcycle), n = csrr(minstret);
		lang_read(line[i], &r);
		a = csrr(mcycle) - a; n = csrr(minstret) - n;
		puts_(line[i]); puts_("\n  "); puts_(r.intent); puts_(", "); num(r.sure * 10000); puts_(" / 10000");
		if (r.from) { puts_(", \""); putn(r.from, r.to - r.from); puts_("\""); }
		puts_(", "); num(r.words); puts_(" words, "); num(a); puts_(" clocks, "); num(n); puts_(" instructions\n");
	}
	puts_("DONE\n");
	R32(SYSCON) = 0x3333;
	for (;;) ;
}
