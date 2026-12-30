/* The smallest program for the boot tests (tools/boot_test.py): says what the boot ROM left,
 * tries to open the debug port by itself, and switches off. */
#include "../g1r1.h"
static void say(const char *s) { while (*s) uart_putc(UART0, *s++); }
static void num(uint32_t v) { for (int i = 28; i >= 0; i -= 4) uart_putc(UART0, "0123456789abcdef"[v >> i & 15]); }
unsigned long trap(unsigned long cause, unsigned long epc) { say("trap "); num(cause); say("\n"); R32(SYSCON) = 0xFA01; return epc; }
int main(void)
{
	uint32_t before = R32(0x1070000Cul);
	R32(0x1070000Cul) = 1;
	say("HELLO lock "); num(before); say(" then "); num(R32(0x1070000Cul));
	say(" delays "); num(R32(RAMCTL + 12)); say(" rows "); num(R32(RAMCTL + 16)); say("\n");
	R32(SYSCON) = 0x5555;
	for (;;) ;
}
