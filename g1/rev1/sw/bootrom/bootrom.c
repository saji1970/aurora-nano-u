/* Aurora G1 rev 1 boot ROM.
 *
 * At power-on it starts Aurora OS from the built-in storage, like a phone.
 * It starts only software that is signed with our key: the public half of the key is part of
 * this ROM, and a finished chip cannot be told to skip the check.
 *
 * GPIO_IN[1:0] can force another source:
 *   0  built-in storage (eMMC); if that holds no valid system, the SD card
 *   1  SD card (first installation, or repair)
 *   2  DRAM already holds the software and, at HEADER, its signed header (simulation, debugger)
 * The header and the signature are sectors 1 and 2 of the storage or card. Their format is
 * described in scripts/mkboot.py, the reasons in docs/secure-boot.md.
 * The picture at SPLASH goes on the screen as soon as it is loaded and checked.
 */
#include "../emmc.h"
#include "../panel.h"
#include "boot_key.h"

#define SEC    0x10700000ul           /* rtl/g1r1_secure.sv */
#define HEADER 0x87FFE000ul           /* 512 bytes, then 384 of signature */
#define TAIL   0x87FFE400ul           /* the last block or two of what is being hashed */
#define LIMIT  0x7FFE000u             /* files stay below the header and the stack */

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

/* ------------------------------------------------------------ is it ours? */
static void sha_run(uint32_t first, uint32_t addr, uint32_t blocks)
{
	R32(SEC + 4) = addr; R32(SEC + 8) = blocks; R32(SEC) = first ? 1 : 2;
	while (R32(SEC) & 1) ;
}

/* SHA-256 of RAM, by the hardware; the result is in its registers */
static void sha256(uint32_t addr, uint32_t bytes)
{
	volatile uint64_t *in = (uint64_t *)UNCACHED(addr + (bytes & ~63u)), *out = (uint64_t *)UNCACHED(TAIL);
	uint32_t rest = bytes & 63, n = rest < 56 ? 8 : 16, first = 1;

	asm volatile("fence");
	for (uint32_t i = 0; i < n; i++) {              /* the rest of the data, a one bit, zeros, the length in bits */
		uint64_t d = i < 8 && 8 * i < rest ? in[i] : 0;
		if (i == rest / 8) { uint32_t b = 8 * (rest & 7); d = (d & ((1ull << b) - 1)) | 0x80ull << b; }
		if (i == n - 1) for (int k = 0; k < 5; k++) d |= ((uint64_t)bytes * 8 >> 8 * k & 0xFF) << (56 - 8 * k);
		out[i] = d;
	}
	asm volatile("fence");
	if (bytes >= 64) { sha_run(1, addr, bytes / 64); first = 0; }
	sha_run(first, TAIL, n / 8);
}

/* r = a * b / 2^3072 mod n (Montgomery); r may be a or b */
#define L 48
typedef unsigned __int128 u128;
static uint64_t sub_n(uint64_t *r)              /* r -= n, returns the borrow */
{
	uint64_t c = 0;
	for (int i = 0; i < L; i++) { u128 d = (u128)r[i] - key_n[i] - c; r[i] = d; c = (uint64_t)(d >> 64) & 1; }
	return c;
}
static int below_n(const uint64_t *a)
{
	for (int i = L - 1; i >= 0; i--) if (a[i] != key_n[i]) return a[i] < key_n[i];
	return 0;
}
static void mont(uint64_t *r, const uint64_t *a, const uint64_t *b)
{
	uint64_t t[L], top = 0;
	for (int i = 0; i < L; i++) t[i] = 0;
	for (int i = 0; i < L; i++) {
		u128 x = (u128)a[i] * b[0] + t[0], y;
		uint64_t m = (uint64_t)x * KEY_INV, c = x >> 64, d;
		y = (u128)m * key_n[0] + (uint64_t)x; d = y >> 64;
		for (int j = 1; j < L; j++) {
			x = (u128)a[i] * b[j] + t[j] + c; c = x >> 64;
			y = (u128)m * key_n[j] + (uint64_t)x + d; d = y >> 64;
			t[j - 1] = y;
		}
		x = (u128)c + d + top; t[L - 1] = x; top = x >> 64;
	}
	if (top || !below_n(t)) sub_n(t);
	for (int i = 0; i < L; i++) r[i] = t[i];
}

/* Is the signature behind the header right? RSA with exponent 65537: signature^65537 mod n must be
 * 00 01 FF .. FF 00, the fixed text that names SHA-256, and the hash of the header. All of its
 * 384 bytes are compared. */
static int signed_by_us(void)
{
	static const uint8_t name[19] = {0x30, 0x31, 0x30, 0x0d, 0x06, 0x09, 0x60, 0x86, 0x48, 0x01, 0x65, 0x03, 0x04, 0x02, 0x01, 0x05, 0x00, 0x04, 0x20};
	const uint8_t *sig = (uint8_t *)UNCACHED(HEADER + 512);
	uint64_t s[L], r[L], x[L];
	uint32_t bad = 0;

	for (int i = 0; i < L; i++) {
		s[i] = 0; r[i] = 0;
		for (int k = 0; k < 8; k++) s[i] |= (uint64_t)sig[383 - 8 * i - k] << (8 * k);
	}
	if (!below_n(s)) return 0;
	sub_n(r);                                       /* 2^3072 - n = 2^3072 mod n */
	for (int k = 0; k < 96; k++) {                  /* times 2^96 */
		uint64_t c = 0;
		for (int i = 0; i < L; i++) { uint64_t o = r[i] >> 63; r[i] = r[i] << 1 | c; c = o; }
		if (c || !below_n(r)) sub_n(r);
	}
	for (int k = 0; k < 5; k++) mont(r, r, r);      /* 2^(3072 + 96 * 32) = 2^6144 mod n */
	mont(x, s, r);
	for (int k = 0; k < 16; k++) mont(x, x, x);
	mont(x, x, s);

	sha256(HEADER, 512);
	for (int i = 0; i < 384; i++) {
		uint8_t b = x[(383 - i) / 8] >> 8 * ((383 - i) % 8), want = 0xFF;
		if (i == 0 || i == 332) want = 0;
		else if (i == 1) want = 1;
		else if (i >= 352) want = R32(SEC + 0x20 + ((i - 352) & ~3)) >> 8 * (3 - (i & 3));
		else if (i > 332) want = name[i - 333];
		bad |= b ^ want;
	}
	return !bad;
}

/* Does the RAM hold the file with this hash? */
static int right_file(uint32_t addr, uint32_t bytes, const uint8_t *hash)
{
	uint32_t bad = 0;
	sha256(addr, bytes);
	for (int i = 0; i < 32; i++) bad |= hash[i] ^ (uint8_t)(R32(SEC + 0x20 + (i & ~3)) >> 8 * (3 - (i & 3)));
	return !bad;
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

/* Load everything from one source and check it: 0, or an error code. */
static int load(int from, uint32_t *entry)
{
	const uint32_t *h = (uint32_t *)UNCACHED(HEADER);
	int (*rd)(uint32_t, uint32_t, uint8_t *) = from ? sd_read : emmc_read;

	if (from == 0 && emmc_init()) return 1;
	if (from == 1 && sd_init()) return 1;
	if (from != 2 && rd(1, 1024, (uint8_t *)HEADER)) return 2;
	asm volatile("fence");
	if (h[0] != 0x4F525541 || h[1] != 0x32474152 || h[3] > 10) return 3;             /* "AURO" "RAG2" */
	if (!signed_by_us()) return 7;
	for (uint32_t i = 0; i < h[3]; i++) {
		const uint32_t *f = h + 8 + 12 * i;
		uint32_t a = f[0], n = f[2];
		puts_("  "); hex(a); puts_(", bytes "); hex(n); puts_("\n");
		if ((a & 7) || a < DRAM || a - DRAM > LIMIT || n > LIMIT - (a - DRAM) || ((n + 511) & ~511u) > LIMIT - (a - DRAM)) return 4;
		if (from != 2 && rd(f[1], n, (uint8_t *)(uintptr_t)a)) return 5;
		if (!right_file(a, n, (const uint8_t *)(f + 4))) return 6;
		if (a == SPLASH) splash();
	}
	*entry = h[2];
	R32(SEC + 12) = 2 | (h[4] & 1);                 /* the debug port, for this software; then fixed */
	return 0;
}

unsigned long main(void)
{
	uint32_t from = R32(SYSCON + 0x0C) & 3, entry, tuned = R32(RAMCTL + 0x10);
	int e = 0;

	R32(SEC + 12) = 0;                              /* the last program may have had the debug port open */
	uart_init(UART0, 115200);
	puts_("\nAurora G1 rev 1 boot ROM\n");
	if (tuned) { puts_(tuned >> 30 & 1 ? "RAM delays " : "RAM delays not found "); hex(R32(RAMCTL + 12)); puts_(" of rows "); hex(tuned & 0x3F003F); puts_("\n"); }
	for (int s = from == 3 ? 0 : from; s < 3; s++) {
		if (s == 2 && from != 2) break;
		puts_(s == 2 ? "boot: DRAM\n" : s ? "boot: SD card\n" : "boot: built-in storage\n");
		if (!(e = load(s, &entry))) return entry;
		puts_("boot: error "); hex(e); puts_(e == 7 ? ", not signed by us\n" : e == 6 ? ", file changed\n" : "\n");
	}
	R32(SYSCON) = 0xFA00 | e;
	for (;;) ;
}
