/* 320 x 240 RGB565 camera picture to the 96 x 96 RGB565 picture of the person
 * detector: every new pixel is the exact average, rounded, of the 10/3 x 5/2 old
 * ones it covers. tools/make_net.py repeats it bit for bit.
 *
 * All three colours are added at once: green moves to bit 37, red stays at bit
 * 11 and blue at bit 0, and every sum (weights 50 in all) fits before the next. */
#ifndef SHRINK_H
#define SHRINK_H
#include <stdint.h>
static inline uint64_t shrink_px(uint64_t p) { return (p | p << 32) & 0x07E00000F81Full; }
static inline uint16_t shrink_avg(uint64_t s)
{
	uint32_t b = s & 0x7FF, r = s >> 11 & 0x7FF, g = s >> 37;

	/* (v + 25) / 50, exact for v up to 50 x 63 */
	return ((r + 25) * 5243u >> 18) << 11 | ((g + 25) * 5243u >> 18) << 5 | (b + 25) * 5243u >> 18;
}
static void shrink_96(const uint16_t *src, uint16_t *dst)
{
	for (int y = 0; y < ROWS; y++) {
		/* three rows with weights 2 2 1, then 1 2 2: x and z twice, w once */
		const uint16_t *a = src + 320 * (5 * y / 2), *x = a + 320 * (y & 1), *z = x + 320, *w = y & 1 ? a : a + 640;
		uint64_t c[10];
		for (int i = 0; i < 32; i++, x += 10, z += 10, w += 10, dst += 3) {
#define C(n) c[n] = 2 * (shrink_px(x[n]) + shrink_px(z[n])) + shrink_px(w[n])
			C(0); C(1); C(2); C(3); C(4); C(5); C(6); C(7); C(8); C(9);
#undef C
			dst[0] = shrink_avg(3 * (c[0] + c[1] + c[2]) + c[3]);
			dst[1] = shrink_avg(2 * (c[3] + c[6]) + 3 * (c[4] + c[5]));
			dst[2] = shrink_avg(c[6] + 3 * (c[7] + c[8] + c[9]));
		}
	}
}
#endif
