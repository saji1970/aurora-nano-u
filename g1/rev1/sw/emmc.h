/* Built-in storage (eMMC) for the boot ROM and the self test: polled, no
 * writable statics. Functions return 0 or the error bits of the controller. */
#ifndef G1R1_EMMC_H
#define G1R1_EMMC_H
#include "g1r1.h"
#define E_R1   (1u << 6)
#define E_R2   (2u << 6)
#define E_R3   (3u << 6)
#define E_DATA (1u << 8)
#define E_READ (1u << 9)
#define E_BUSY (1u << 10)

static uint32_t emmc_cmd(uint32_t cmd, uint32_t arg)
{
	uint32_t s;
	R32(EMMC + 0x18) = 0x3F;
	R32(EMMC + 0x08) = arg;
	R32(EMMC + 0x0C) = cmd;
	do s = R32(EMMC + 0x18); while (!(s & 0x0C) && (s >> 31));      /* an error may leave the data side waiting */
	if (s & 0x3C) R32(EMMC + 0x04) = (R32(EMMC + 0x04) & 1) | 4;
	return s & 0x3C;
}

/* p: physical address, 8-byte aligned; the caches must not hold it */
static uint32_t emmc_blocks(int write, uint32_t lba, uint32_t n, uint32_t p)
{
	uint32_t e = emmc_cmd(23 | E_R1, n);
	R32(EMMC + 0x10) = n; R32(EMMC + 0x14) = p;
	return e ? e : emmc_cmd(write ? 25 | E_R1 | E_DATA : 18 | E_R1 | E_DATA | E_READ, lba);
}

static uint32_t emmc_init(void)
{
	uint32_t e, n = 1000;
	R32(EMMC + 0x00) = CPU_HZ / (2 * 400000);       /* 400 kHz while identifying */
	R32(EMMC + 0x04) = 2;
	for (volatile int i = 0; i < 20; i++) ;
	R32(EMMC + 0x04) = 0;
	for (volatile int i = 0; i < 2000; i++) ;       /* the chip's reset recovery, 200 us */
	emmc_cmd(0, 0);
	do if ((e = emmc_cmd(1 | E_R3, 0x40FF8080))) return e; while (!(R32(EMMC + 0x20) >> 31) && --n);
	if (!n) return 0x80;
	if ((e = emmc_cmd(2 | E_R2, 0)) || (e = emmc_cmd(3 | E_R1, 1u << 16)) || (e = emmc_cmd(7 | E_R1 | E_BUSY, 1u << 16)))
		return e;
	R32(EMMC + 0x00) = 0;                           /* 25 MHz */
	if ((e = emmc_cmd(6 | E_R1 | E_BUSY, 0x03B70200))) return e;      /* 8 data lines */
	R32(EMMC + 0x04) = 1;
	return 0;
}
#endif
