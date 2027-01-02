/* The language model: what does the wearer want? A small transformer that runs on
 * the processor alone, from /lib/lang.net. Trained in ../../lang; the file format is
 * in lang/export.py, and the arithmetic must stay the same as in lang/net.py. */
#include <errno.h>
#include <string.h>
#include "lang.h"

#define DIM	128			/* fixed sizes keep the loops fast; the file must agree */
#define HEADS	4
#define HDIM	(DIM / HEADS)
#define FFN	256
#define WORDS	40			/* with the start mark in front */

struct head {
	char magic[4];
	uint32_t version, dim, heads, layers, ff, maxlen, tri, intents, words, rows;
	float vscale, tscale;
	uint32_t pad[3];
	char name[48][8];
};

static const struct head *H;
static const uint32_t *key;		/* hashes of the known words, sorted */
static const uint16_t *row;		/* their rows in vec */
static const int8_t *vec, *tri;
static const float *net;

#define UP8(n) (((n) + 7) & ~(size_t)7)

int lang_init(const void *file, size_t size)
{
	const struct head *h = file;
	const char *p = file;

	H = NULL;
	if (size < sizeof *h || memcmp(h->magic, "ALNG", 4) || h->version != 3 || h->dim != DIM || h->heads != HEADS ||
	    h->ff != FFN || h->maxlen != WORDS || h->layers > 16 || h->intents < 1 || h->intents > 48 ||
	    h->words < 1 || h->words > 65535 || h->rows < 1 || h->rows > 65535 || h->tri < 1 || h->tri > 65536)
		return -ENOEXEC;
	size_t f = 4 * DIM + WORDS * DIM + (DIM + 1) * DIM +
		   h->layers * (4 * DIM + (DIM + 1) * 3 * DIM + (DIM + 1) * DIM + (DIM + 1) * FFN + (FFN + 1) * DIM) +
		   2 * DIM + (DIM + 1) * (h->intents + 2);
	size_t a = sizeof *h, b = a + UP8(4ul * h->words), c = b + UP8(2ul * h->words), d = c + UP8((size_t)h->rows * DIM),
	       e = d + UP8((size_t)h->tri * DIM);
	if (size != e + UP8(4 * f))
		return -ENOEXEC;
	key = (const void *)(p + a); row = (const void *)(p + b); vec = (const void *)(p + c); tri = (const void *)(p + d); net = (const void *)(p + e);
	for (uint32_t i = 0; i < h->words; i++)
		if (row[i] >= h->rows) return -ENOEXEC;
	H = h;
	return 0;
}

/* e^x for x <= 0, close enough for a softmax */
static float expo(float x)
{
	union { float f; int32_t i; } u;

	if (x < -80) return 0;
	x *= 1.44269504f;
	int n = (int)x - 1;
	float r = (x - n) * 0.69314718f;			/* 0 .. 1.4 */
	r = 1 + r * (1 + r * (.5f + r * (.16666667f + r * (.04166667f + r * (.00833333f + r * (.00138889f + r * .00019841f))))));
	u.f = r; u.i += n * (1 << 23);
	return u.f;
}
static void softmax(float *v, int n)
{
	float top = v[0], sum = 0;
	for (int i = 1; i < n; i++) if (v[i] > top) top = v[i];
	for (int i = 0; i < n; i++) sum += v[i] = expo(v[i] - top);
	for (int i = 0; i < n; i++) v[i] /= sum;
}

/* y = W x + b for n words. Eight words at a time: the RAM is slow and shared with the display,
 * and each weight is read once for all of them. It also keeps the floating point unit busy,
 * because the eight sums do not wait for each other. */
#define TOGETHER 8
static const float *linear(const float *w, const float *x, int in, float *y, int out, int n)
{
	static float t[FFN][TOGETHER];	/* values left over from before only reach sums that are not used */
	const float *b = w + in * out;

	for (int g = 0; g < n; g += TOGETHER) {
		int m = n - g < TOGETHER ? n - g : TOGETHER;
		for (int i = 0; i < in; i++)
			for (int k = 0; k < m; k++) t[i][k] = x[(g + k) * in + i];
		const float *p = w;
		for (int o = 0; o < out; o++, p += in) {
			float s0 = b[o], s1 = s0, s2 = s0, s3 = s0, s4 = s0, s5 = s0, s6 = s0, s7 = s0;
			const float *q = t[0];
			if (m > 4)
				for (int i = 0; i < in; i++, q += TOGETHER) {
					float u = p[i];
					s0 += u * q[0]; s1 += u * q[1]; s2 += u * q[2]; s3 += u * q[3];
					s4 += u * q[4]; s5 += u * q[5]; s6 += u * q[6]; s7 += u * q[7];
				}
			else
				for (int i = 0; i < in; i++, q += TOGETHER) {
					float u = p[i];
					s0 += u * q[0]; s1 += u * q[1]; s2 += u * q[2]; s3 += u * q[3];
				}
			float s[TOGETHER] = { s0, s1, s2, s3, s4, s5, s6, s7 };
			for (int k = 0; k < m; k++) y[(g + k) * out + o] = s[k];
		}
	}
	return b + out;
}
static const float *layernorm(const float *w, const float *x, float *y, int n)
{
	for (; n--; x += DIM, y += DIM) {
		float m = 0, v = 0;
		for (int i = 0; i < DIM; i++) m += x[i];
		m /= DIM;
		for (int i = 0; i < DIM; i++) v += (x[i] - m) * (x[i] - m);
		v = 1 / __builtin_sqrtf(v / DIM + 1e-5f);
		for (int i = 0; i < DIM; i++) y[i] = (x[i] - m) * v * w[i] + w[DIM + i];
	}
	return w + 2 * DIM;
}
static void attention(const float *z, float *out, int n)
{
	for (int h = 0; h < HEADS; h++)
		for (int i = 0; i < n; i++) {
			const float *q = z + i * 3 * DIM + h * HDIM;
			float a[WORDS], o[HDIM] = { 0 };
			for (int j = 0; j < n; j++) {
				const float *k = z + j * 3 * DIM + DIM + h * HDIM;
				float s0 = 0, s1 = 0, s2 = 0, s3 = 0;
				for (int d = 0; d < HDIM; d += 4) { s0 += q[d] * k[d]; s1 += q[d + 1] * k[d + 1]; s2 += q[d + 2] * k[d + 2]; s3 += q[d + 3] * k[d + 3]; }
				a[j] = (s0 + s1 + s2 + s3) * 0.17677670f;	/* 1 / sqrt(32) */
			}
			softmax(a, n);
			for (int j = 0; j < n; j++) {
				const float *v = z + j * 3 * DIM + 2 * DIM + h * HDIM;
				for (int d = 0; d < HDIM; d++) o[d] += a[j] * v[d];
			}
			memcpy(out + i * DIM + h * HDIM, o, sizeof o);
		}
}

static uint32_t fnv(const char *s, int n)
{
	uint32_t h = 0x811C9DC5;
	while (n--) h = (h ^ (uint8_t)*s++) * 0x01000193;
	return h;
}
/* the numbers that stand for one word */
static void embed(const char *w, int n, float *x)
{
	const float *special = net, *fill = net + 3 * DIM;	/* start, short number, long number; filler */
	uint32_t h = fnv(w, n), lo = 0, hi = H->words;

	for (int i = 0; i < n; i++)
		if (w[i] >= '0' && w[i] <= '9') { memcpy(x, special + (n > 2 ? 2 : 1) * DIM, DIM * sizeof *x); return; }
	while (lo < hi) { uint32_t m = (lo + hi) / 2; if (key[m] < h) lo = m + 1; else hi = m; }
	if (lo < H->words && key[lo] == h) {
		const int8_t *v = vec + row[lo] * DIM;
		for (int d = 0; d < DIM; d++) x[d] = v[d] * H->vscale + fill[d];
		return;
	}
	char s[24]; int32_t sum[DIM] = { 0 };			/* not known: its groups of three letters */
	if (n > 22) n = 22;
	s[0] = '<'; memcpy(s + 1, w, n); s[n + 1] = '>';
	for (int i = 0; i < n; i++) {
		const int8_t *v = tri + fnv(s + i, 3) % H->tri * DIM;
		for (int d = 0; d < DIM; d++) sum[d] += v[d];
	}
	for (int d = 0; d < DIM; d++) x[d] = (sum[d] * H->tscale + fill[d] * (24 - n) * (1 / 24.f)) / n;
}

static int split(const char *line, struct lang_word *w, char low[][32])
{
	int n = 0;
	for (const char *p = line; *p && n < WORDS - 1; ) {
		int k = 0, some = 0;
		const char *s = p;
		for (; *p; p++) {
			char c = *p >= 'A' && *p <= 'Z' ? *p + 32 : *p;
			if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '\'' || c == '+')) break;
			if (c != '\'') some = 1;
			if (k < 32) low[n][k++] = c;
		}
		if (some) w[n++] = (struct lang_word){ s, p, k };
		if (*p && p == s) p++;
	}
	return n;
}

int lang_read(const char *line, struct lang *r)
{
	static float x[WORDS * DIM], y[WORDS * DIM], z[WORDS * 3 * DIM], in[WORDS * DIM];
	static struct lang_word word[WORDS];
	static char low[WORDS][32];

	if (!H) return -ENOENT;
	int n = split(line, word, low) + 1;
	const float *f = net + 4 * DIM, *pos = f;
	memcpy(in, net, DIM * sizeof *in);
	for (int i = 1; i < n; i++) embed(low[i - 1], word[i - 1].len, in + i * DIM);
	f = linear(f + WORDS * DIM, in, DIM, x, DIM, n);
	for (int i = 0; i < n * DIM; i++) x[i] += pos[i];
	for (uint32_t l = 0; l < H->layers; l++) {
		f = layernorm(f, x, y, n);
		f = linear(f, y, DIM, z, 3 * DIM, n);
		attention(z, y, n);
		f = linear(f, y, DIM, z, DIM, n);
		for (int i = 0; i < n * DIM; i++) x[i] += z[i];
		f = layernorm(f, x, y, n);
		f = linear(f, y, DIM, z, FFN, n);
		for (int i = 0; i < n * FFN; i++) if (z[i] < 0) z[i] = 0;
		f = linear(f, z, FFN, y, DIM, n);
		for (int i = 0; i < n * DIM; i++) x[i] += y[i];
	}
	f = layernorm(f, x, y, n);
	float p[48], s[WORDS * 2], len = 1e-9f;
	f = linear(f, y, DIM, p, H->intents, 1);
	linear(f, y, DIM, s, 2, n);
	for (int i = 0; i < DIM; i++) len += y[i] * y[i];
	len = 1 / __builtin_sqrtf(len);
	for (int i = 0; i < DIM; i++) r->sense[i] = y[i] * len;
	softmax(p, H->intents);

	int k = 0, a = 1, b = 1;
	for (uint32_t i = 1; i < H->intents; i++) if (p[i] > p[k]) k = i;
	for (int i = 2; i < n; i++) { if (s[2 * i] > s[2 * a]) a = i; if (s[2 * i + 1] > s[2 * b + 1]) b = i; }
	memcpy(r->intent, H->name[k], 8); r->intent[8] = 0;
	r->sure = p[k];
	r->words = n - 1;
	r->from = r->to = NULL;
	if (n > 1 && b >= a) {
		r->from = word[a - 1].from;
		/* the end of the line when the message goes on to the last word that fits */
		r->to = b == n - 1 ? line + strlen(line) : word[b - 1].to;
	}
	return 0;
}

#ifndef LANG_NO_FILES
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#ifndef LANG_NET
#define LANG_NET "/lib/lang.net"
#endif
int lang_open(void)
{
	struct stat s;
	int f = open(LANG_NET, O_RDONLY | O_CLOEXEC), e = 0;

	if (f < 0) return -errno;
	void *p = MAP_FAILED;
	if (fstat(f, &s) || (p = mmap(NULL, s.st_size, PROT_READ, MAP_PRIVATE | MAP_POPULATE, f, 0)) == MAP_FAILED) e = -errno;
	else if ((e = lang_init(p, s.st_size))) munmap(p, s.st_size);
	close(f);
	return e;
}
#endif
