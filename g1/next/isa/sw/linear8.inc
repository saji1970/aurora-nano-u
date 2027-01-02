/* y = W x + b with 8-bit weights and 8-bit inputs, in place of lang.c's floating-point version.
 * Each row of W and each word of x has its own scale. LINEAR8: 1 plain multiplications (two words
 * per multiplication), 2 the glasses instruction ag.dot8. Both give the same bits. */
#include "glasses.h"
#ifdef COUNT_MATRIX				/* clocks in the multiplications alone, without scaling before and after */
extern uint64_t matrix_clocks;
#define MC_ ({ uint64_t v_; asm volatile("csrr %0, mcycle" : "=r"(v_)); v_; })
#else
#define MC_ 0
#endif
static inline float absmax8_(const float *x, int n)
{
	float a = 0, b = 0;
	for (int i = 0; i < n; i += 2) { a = __builtin_fmaxf(a, __builtin_fabsf(x[i])); b = __builtin_fmaxf(b, __builtin_fabsf(x[i + 1])); }
	return a > b ? a : b;
}
static inline long round8_(float v)
{
#ifdef __riscv
	long r; asm("fcvt.w.s %0, %1, rne" : "=r"(r) : "f"(v)); return r;
#else
	return __builtin_lrintf(v);
#endif
}
static const float *linear(const float *net, const float *x, int in, float *y, int out, int n)
{
	const int8_t *w = (const int8_t *)net;
	const float *scale = (const float *)(w + in * out), *b = scale + out;
	for (int g = 0; g < n; g += 8) {
		int m = n - g < 8 ? n - g : 8;
		float s[8];
#if LINEAR8 == 2
		static uint64_t t[FFN / 8][8];
#else
		static int64_t t[FFN][4];
#endif
		for (int k = 0; k < m; k++) {
			const float *v = x + (g + k) * in;
			float a = absmax8_(v, in), u = a > 0 ? 127 / a : 0;
			s[k] = a * (1 / 127.f);
#if LINEAR8 == 2
			for (int i = 0; i < in; i += 8) {
				uint64_t r = 0;
				for (int j = 0; j < 8; j++) r |= (uint64_t)(round8_(v[i + j] * u) & 255) << 8 * j;
				t[i / 8][k] = r;
			}
#else
			if (k & 1) for (int i = 0; i < in; i++) t[i][k / 2] += (int64_t)((uint64_t)round8_(v[i] * u) << 32);
			else for (int i = 0; i < in; i++) t[i][k / 2] = round8_(v[i] * u);
#endif
		}
#if LINEAR8 == 2
		const uint64_t *p = (const uint64_t *)w;
		for (int o = 0; o < out; o++, p += in / 8) {
			uint64_t c_ = MC_; (void)c_;
			long a0 = 0, a1 = 0, a2 = 0, a3 = 0, a4 = 0, a5 = 0, a6 = 0, a7 = 0;
			/* four loads, four products, four sums: none waits for the one just before it */
			#define FOUR_(j, r0, r1, r2, r3) { \
				uint64_t q0 = q[j], q1 = q[j + 1], q2 = q[j + 2], q3 = q[j + 3]; \
				int64_t d0 = ag_dot8(u, q0), d1 = ag_dot8(u, q1), d2 = ag_dot8(u, q2), d3 = ag_dot8(u, q3); \
				r0 += d0; r1 += d1; r2 += d2; r3 += d3; }
			if (m > 4) for (int i = 0; i < in / 8; i++) { uint64_t u = p[i]; const uint64_t *q = t[i]; FOUR_(0, a0, a1, a2, a3) FOUR_(4, a4, a5, a6, a7) }
			else for (int i = 0; i < in / 8; i++) { uint64_t u = p[i]; const uint64_t *q = t[i]; FOUR_(0, a0, a1, a2, a3) }
			long a[8] = { a0, a1, a2, a3, a4, a5, a6, a7 };
#else
		const int8_t *p = w;
		for (int o = 0; o < out; o++, p += in) {
			uint64_t c_ = MC_; (void)c_;
			int64_t c0 = 0, c1 = 0, c2 = 0, c3 = 0;
			if (m > 4) for (int i = 0; i < in; i++) { int64_t u = p[i]; const int64_t *q = t[i]; c0 += u * q[0]; c1 += u * q[1]; c2 += u * q[2]; c3 += u * q[3]; }
			else for (int i = 0; i < in; i++) { int64_t u = p[i]; const int64_t *q = t[i]; c0 += u * q[0]; c1 += u * q[1]; }
			#define LO_(c) (long)(int32_t)(c)
			#define HI_(c) (long)(int32_t)((c - (int32_t)(c)) >> 32)
			long a[8] = { LO_(c0), HI_(c0), LO_(c1), HI_(c1), LO_(c2), HI_(c2), LO_(c3), HI_(c3) };
#endif
#ifdef COUNT_MATRIX
			matrix_clocks += MC_ - c_;
#endif
			for (int k = 0; k < m; k++) y[(g + k) * out + o] = b[o] + (float)a[k] * scale[o] * s[k];
		}
	}
	return b + out;
}
