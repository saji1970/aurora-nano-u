/* The Aurora glasses instructions for C programs. Without AG_HW the same results come from plain C,
 * so that a program can be tried on any computer. See ../rtl/g1x_ops.sv. */
#ifndef GLASSES_H
#define GLASSES_H
#include <stdint.h>
#ifdef AG_HW
#define AG_(n, a, b) ({ uint64_t r_; asm(".insn r CUSTOM_0, 7, " #n ", %0, %1, %2" : "=r"(r_) : "r"((uint64_t)(a)), "r"((uint64_t)(b))); r_; })
#define ag_blend(px, cover) AG_(0, px, cover)
#define ag_diff(a, b)       AG_(1, a, b)
#define ag_dot8(a, b)       ((int64_t)AG_(2, a, b))
#else
static inline uint64_t ag_blend(uint64_t p, uint64_t t)
{
	uint64_t y = 0;
	for (int i = 0; i < 4; i++) {
		unsigned q = p >> 16 * i & 0xFFFF, a = t >> 8 * i & 255, n = 255 - a, c = t >> 32 & 0xFFFF;
		y |= (uint64_t)((((q >> 11) * n + (c >> 11) * a + 127) / 255) << 11 | (((q >> 5 & 63) * n + (c >> 5 & 63) * a + 127) / 255) << 5 |
				((q & 31) * n + (c & 31) * a + 127) / 255) << 16 * i;
	}
	return y;
}
static inline int ag_y_(unsigned p) { return 2 * (p >> 11) + 2 * (p >> 5 & 63) + (p & 31); }
static inline uint64_t ag_diff(uint64_t a, uint64_t b)
{
	uint64_t s = 0;
	for (int i = 0; i < 4; i++) { int d = ag_y_(a >> 16 * i & 0xFFFF) - ag_y_(b >> 16 * i & 0xFFFF); s += d < 0 ? -d : d; }
	return s;
}
static inline int64_t ag_dot8(uint64_t a, uint64_t b)
{
	int64_t s = 0;
	for (int i = 0; i < 8; i++) s += (int8_t)(a >> 8 * i) * (int8_t)(b >> 8 * i);
	return s;
}
#endif
#endif
