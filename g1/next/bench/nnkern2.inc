static inline __attribute__((always_inline)) int8_t scale(int32_t a, const struct layer *l, int c)
{
	int r = l->r[c]; int64_t p = (int64_t)a * l->m[c];
	int32_t q = (int32_t)((p + (1ll << 30)) >> 31), mask = (1 << r) - 1;
	int32_t v = (q >> r) + ((q & mask) > (mask >> 1) + (q < 0)) + l->zo;
	if (l->once) v = (int32_t)((p + (1ll << (30 + r))) >> (31 + r)) + l->zo;    /* fully connected: rounded once */
	return v < l->lo ? l->lo : v > l->hi ? l->hi : v;
}
/* The inner loops are functions of their own that store nothing on the way: a
 * store costs about 16 clocks on this chip (the cache writes through to RAM). */
/* one output pixel of a convolution; x: its n input values */
static __attribute__((noinline)) void point(const struct layer *l, const int8_t *x, int n, int8_t *out)
{
	const int8_t *w = l->w;
	for (int c = 0; c < l->Co; c++) {
		int32_t a = l->b[c]; const int8_t *v = x, *e = x + (n & ~3), *z = x + n;
		for (; v != e; w += 4, v += 4) { a += w[0] * v[0]; a += w[1] * v[1]; a += w[2] * v[2]; a += w[3] * v[3]; }
		for (; v != z; ) a += *w++ * *v++;
		out[c] = scale(a, l, c);
	}
}
/* 3 x 3 pixels, C channels each; p: the nine pixels */
static __attribute__((noinline)) void deep3(const struct layer *l, const int8_t *const *p, int8_t *out)
{
	int C = l->C; const int8_t *w = l->w;
	for (int c = 0; c < C; c++) {
		const int8_t *v = w + c; int32_t a = l->b[c];
		for (int i = 0; i < 9; i++, v += C) a += *v * p[i][c];
		out[c] = scale(a, l, c);
	}
}
static int8_t border_[HARTS][256], patch_[HARTS][256];
static void run(const struct layer *l, const int8_t *in, int8_t *out)
{
	int k = l->k, C = l->C; const int8_t *p[9];
	for (int i = 0; i < C; i++) border[i] = l->zi;
	for (int y = 0; y < l->Ho; y++) for (int x = 0; x < l->Wo; x++, out += l->Co) {
		for (int j = 0; j < k; j++) for (int i = 0; i < k; i++) {
			int yy = y * l->s - l->pt + j, xx = x * l->s - l->pl + i;
			p[j * k + i] = yy >= 0 && yy < l->H && xx >= 0 && xx < l->W ? in + (yy * l->W + xx) * C : border;
		}
		if (l->dw) { deep3(l, p, out); continue; }
		if (k == 1) { point(l, p[0], C, out); continue; }
		int n = 0;
		for (int i = 0; i < k * k; i++) for (int g = 0; g < C; g++) patch[n++] = p[i][g];
		point(l, patch, n, out);
	}
}
