/* The first display on the serial display port: JBD 0.13" green micro-LED projector, JBD4010
 * inside. Everything that is particular to it is here, not in the hardware. */
#ifndef PANEL_H
#define PANEL_H
#include "g1r1.h"

#define PANEL_LINES 0xE4                              /* D3 = high bit; not confirmed by JBD */
static inline void panel_wait(void) { while (R32(PANEL + 4) & 1) ; }
static uint8_t panel_byte(uint8_t b, int more)
{
	panel_wait(); R32(PANEL + 0x1C) = b | (more ? 0x100 : 0); panel_wait();
	return R32(PANEL + 0x1C);
}
static void panel_us(unsigned us)
{
	uint64_t t, n; asm volatile("csrr %0, mcycle" : "=r"(t));
	do asm volatile("csrr %0, mcycle" : "=r"(n)); while (n - t < us * (CPU_HZ / 1000000));
}

/* identity, 0x4010 for the JBD4010; one empty byte comes first */
static uint32_t panel_id(void)
{
	uint32_t v;
	panel_byte(0x9F, 1); panel_byte(0, 1); v = panel_byte(0, 1) << 8;
	return v | panel_byte(0, 0);
}

/* opcode, number of values, values; opcode 0 = wait 1 ms times the count */
static const uint8_t panel_start[] = {
	0x66, 0,  0, 1,  0x99, 0,  0, 10,             /* reset enable, reset */
	0x06, 0,  0x01, 1, 0x10,                      /* write enable, status 1 */
	0xC0, 2, 0x0C, 0x0A,  0x97, 0,  0, 1,         /* picture offset: centred */
	0x71, 0,  0x73, 0,                            /* normal display, mirrored for the prism */
	0x46, 1, 0x0F,  0x31, 1, 0x04,                /* LED current, status 2 */
	0xA3, 0,  0x97, 0,  0, 1,                     /* display on */
};
static uint32_t panel_init(void)
{
	R32(PANEL) = 1 << 8;                          /* SCK 12 MHz for the commands */
	R32(PANEL + 0x14) = 31 << 16 | PANEL_LINES << 8 | 3;    /* SPI mode 3, 32 clocks between commands */
	if (panel_id() != 0x4010) return 0;           /* another display: none of these commands is for it */
	for (unsigned i = 0; i < sizeof panel_start; ) {
		uint8_t op = panel_start[i++], n = panel_start[i++];
		if (!op) { panel_us(1000 * n); continue; }
		panel_byte(op, n);
		while (n--) panel_byte(panel_start[i++], n);
	}
	return panel_id();
}

/* the first rows of a 640 x 480 RGB565 picture; quad: pixels on four lines */
static void panel_show(uint32_t fb, int rows, int quad, int irq)
{
	panel_wait();
	R32(PANEL + 0x08) = fb; R32(PANEL + 0x0C) = 1280; R32(PANEL + 0x10) = rows << 16 | 640;
	/* header: pixels, row 0 << 10 | column 0, empty byte; one closing byte; then "show" */
	R32(PANEL + 0x18) = quad ? 0x62 : 0x02; R32(PANEL + 0x28) = 0xFF; R32(PANEL + 0x2C) = 5;
	R32(PANEL + 0x30) = 0x97; R32(PANEL + 0x34) = 1 << 8 | 1; R32(PANEL + 0x04) = 2;
	R32(PANEL) = 8 | (quad ? 4 : 0) | (irq ? 2 : 0) | 1;  /* SCK 24 MHz, 4-bit grey, brightest colour */
}
#endif
