/* Aurora G1 rev 1 boot ROM.
 *
 * GPIO_IN[0] selects the boot source:
 *   0  DRAM already holds the software (simulation, or loaded over a debugger)
 *   1  SD card: sector 1 holds a boot table written by scripts/mkboot.py
 *        "AURORAG1", u32 entry address, u32 count, then count times
 *        { u32 load address, u32 first sector, u32 bytes, u32 sum of all bytes }
 */
#include "../g1r1.h"

static void puts_(const char *s) { while (*s) { if (*s == '\n') uart_putc(UART0, '\r'); uart_putc(UART0, *s++); } }
static void hex(unsigned long v) { for (int i = 28; i >= 0; i -= 4) uart_putc(UART0, "0123456789abcdef"[(v >> i) & 15]); }

void rom_trap(unsigned long cause, unsigned long epc)
{
	puts_("\nROM: trap "); hex(cause); puts_(" at "); hex(epc); puts_("\n");
}

static uint8_t spi(uint8_t b)
{
	uint32_t v;
	R32(SPI0 + 0x48) = b;
	while ((v = R32(SPI0 + 0x4C)) & 0x80000000u) ;
	return v;
}

/* Send a command, return the R1 answer. The card stays selected. */
static uint8_t sd_cmd(uint8_t c, uint32_t arg, uint8_t crc)
{
	uint8_t r = 0xFF;
	spi(0xFF);
	spi(0x40 | c); spi(arg >> 24); spi(arg >> 16); spi(arg >> 8); spi(arg); spi(crc);
	for (int i = 0; i < 10 && ((r = spi(0xFF)) & 0x80); i++) ;
	return r;
}

static int sd_init(void)
{
	R32(SPI0 + 0x00) = CPU_HZ / (2 * 400000);      /* 400 kHz while identifying */
	R32(SPI0 + 0x04) = 0; R32(SPI0 + 0x40) = 8u << 16;
	R32(SPI0 + 0x18) = 3;                          /* 80 clocks with the card deselected */
	for (int i = 0; i < 10; i++) spi(0xFF);
	R32(SPI0 + 0x18) = 2;
	if (sd_cmd(0, 0, 0x95) != 1) return 1;
	if (sd_cmd(8, 0x1AA, 0x87) == 1) for (int i = 0; i < 4; i++) spi(0xFF);
	int n = 2000;
	do { sd_cmd(55, 0, 1); } while (sd_cmd(41, 1u << 30, 1) && --n);
	if (!n) return 2;
	if (sd_cmd(58, 0, 1)) return 3;
	uint8_t ocr = spi(0xFF); spi(0xFF); spi(0xFF); spi(0xFF);
	if (!(ocr & 0x40)) return 4;                   /* SDHC/SDXC only */
	R32(SPI0 + 0x00) = 0;                          /* 25 MHz */
	return 0;
}

static int sd_read(uint32_t lba, uint32_t bytes, uint8_t *p, uint32_t *sum)
{
	uint32_t s = 0;
	if (sd_cmd(18, lba, 1)) return 1;
	while (bytes) {
		uint8_t t; long guard = 1000000;
		while ((t = spi(0xFF)) == 0xFF && --guard) ;
		if (t != 0xFE) return 2;
		/* keep the 8-byte FIFOs full: send eight, then read eight */
		for (int i = 0; i < 64; i++) {
			for (int k = 0; k < 8; k++) R32(SPI0 + 0x48) = 0xFF;
			for (int k = 0; k < 8; k++) {
				uint32_t v;
				while ((v = R32(SPI0 + 0x4C)) & 0x80000000u) ;
				if (bytes) { *p++ = v; s += v & 0xFF; bytes--; }
			}
		}
		spi(0xFF); spi(0xFF);                  /* CRC, covered by the sum in the table */
	}
	sd_cmd(12, 0, 1);
	while (spi(0xFF) != 0xFF) ;
	*sum = s;
	return 0;
}

unsigned long main(void)
{
	uart_init(UART0, 115200);
	puts_("\nAurora G1 rev 1 boot ROM\n");
	if (!(R32(SYSCON + 0x0C) & 1)) { puts_("boot: DRAM\n"); return DRAM; }

	uint32_t *tab = (uint32_t *)0x87FFE000ul, sum;
	int e = sd_init();
	if (!e && sd_read(1, 512, (uint8_t *)tab, &sum)) e = 5;
	if (!e && (tab[0] != 0x4F525541 || tab[1] != 0x31474152)) e = 6;    /* "AURO" "RAG1" */
	if (!e && tab[3] > 30) e = 7;
	for (uint32_t i = 0; !e && i < tab[3]; i++) {
		uint32_t *t = tab + 4 + 4 * i;
		puts_("boot: SD -> "); hex(t[0]); puts_(", bytes "); hex(t[2]); puts_("\n");
		if (sd_read(t[1], t[2], (uint8_t *)(uintptr_t)t[0], &sum)) e = 8;
		else if (sum != t[3]) e = 9;
	}
	if (e) { puts_("boot: SD error "); hex(e); puts_("\n"); R32(SYSCON) = 0xFA00 | e; for (;;) ; }
	return tab[2];
}
