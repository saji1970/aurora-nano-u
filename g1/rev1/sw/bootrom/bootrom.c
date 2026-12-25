/* Aurora G1 rev 1 boot ROM.
 *
 * At power-on it starts Aurora OS from the built-in storage, like a phone.
 * GPIO_IN[1:0] can force another source:
 *   0  built-in storage (eMMC); if that holds no system, the SD card
 *   1  SD card (first installation, or repair)
 *   2  DRAM already holds the software (loaded over a debugger, or simulation)
 * Sector 1 of the storage or card is a boot table written by scripts/mkboot.py:
 *   "AURORAG1", u32 entry address, u32 count, then count times
 *   { u32 load address, u32 first sector, u32 bytes, u32 sum }
 * sum: add up all 64-bit words, then add the upper half of the result to the lower.
 * The picture at SPLASH goes on the screen as soon as it is loaded.
 */
#include "../emmc.h"
#include "../panel.h"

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

static int sd_read(uint32_t lba, uint32_t bytes, uint8_t *p)
{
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
				if (bytes) { *p++ = v; bytes--; }
			}
		}
		spi(0xFF); spi(0xFF);                  /* CRC, covered by the sum in the table */
	}
	sd_cmd(12, 0, 1);
	while (spi(0xFF) != 0xFF) ;
	return 0;
}

static int emmc_read(uint32_t lba, uint32_t bytes, uint8_t *p)
{
	return emmc_blocks(0, lba, (bytes + 511) / 512, (uintptr_t)p) != 0;
}

/* Files are padded with zeros to whole sectors. */
static uint32_t sum(uint32_t addr, uint32_t bytes)
{
	uint64_t *p = (uint64_t *)(uintptr_t)addr, s = 0;
	for (uint32_t n = (bytes + 63) / 64; n--; p += 8)
		s += p[0] + p[1] + p[2] + p[3] + p[4] + p[5] + p[6] + p[7];
	return s + (s >> 32);
}

static void splash(void)
{
	if (panel_init() == 0x4010) panel_show(SPLASH, 480, 1, 0);
	if (R32(DISPLAY + 0x28) != 0x44535031) return;                                   /* FPGA board: a screen too */
	R32(DISPLAY + 0x08) = SPLASH; R32(DISPLAY + 0x0C) = 1280;
	R32(DISPLAY + 0x10) = 16 << 16 | 640; R32(DISPLAY + 0x14) = 48 << 16 | 96;       /* 640 x 480, 59.5 Hz */
	R32(DISPLAY + 0x18) = 10 << 16 | 480; R32(DISPLAY + 0x1C) = 33 << 16 | 2;
	R32(DISPLAY + 0x20) = 1; R32(DISPLAY) = 1;
}

/* Load everything from one source: 0, or an error code. */
static int load(int sd, uint32_t *entry)
{
	uint32_t *tab = (uint32_t *)UNCACHED(0x87FFE000ul);
	int (*rd)(uint32_t, uint32_t, uint8_t *) = sd ? sd_read : emmc_read;

	if (sd ? sd_init() : (int)emmc_init()) return 1;
	if (rd(1, 512, (uint8_t *)0x87FFE000ul)) return 2;
	asm volatile("fence");
	if (tab[0] != 0x4F525541 || tab[1] != 0x31474152 || tab[3] > 30) return 3;       /* "AURO" "RAG1" */
	for (uint32_t i = 0; i < tab[3]; i++) {
		uint32_t *t = tab + 4 + 4 * i, a = t[0], n = t[2];
		puts_("  "); hex(a); puts_(", bytes "); hex(n); puts_("\n");
		if (a < DRAM || a - DRAM > 0x7FFE000 || n > 0x7FFE000 - (a - DRAM)) return 4;
		if (rd(t[1], n, (uint8_t *)(uintptr_t)a)) return 5;
		if (sum(a, n) != t[3]) return 6;
		if (a == SPLASH) splash();
	}
	*entry = tab[2];
	return 0;
}

unsigned long main(void)
{
	uint32_t from = R32(SYSCON + 0x0C) & 3, entry;
	int e;

	uart_init(UART0, 115200);
	puts_("\nAurora G1 rev 1 boot ROM\n");
	if (from == 2) { puts_("boot: DRAM\n"); return DRAM; }
	for (int sd = from == 1; sd < 2; sd++) {
		puts_(sd ? "boot: SD card\n" : "boot: built-in storage\n");
		if (!(e = load(sd, &entry))) return entry;
		puts_("boot: error "); hex(e); puts_("\n");
	}
	R32(SYSCON) = 0xFA00 | e;
	for (;;) ;
}
