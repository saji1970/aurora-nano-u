/* Speech recognition: a small streaming Zipformer transducer (see ../../speech) from
 * /lib/speech.net. convert.py has turned the network into a list of plain steps; this file
 * makes the sound spectrum, runs the steps for every 320 ms of sound, and searches the most
 * likely words. Products of weights and values are done in 8-bit whole numbers. */
#include <errno.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include "speech.h"

enum { END, LINEAR, CONV, MATMUL, BIN, UN, COPY, WHERE, SOFTMAX, REDUCE };
enum { ADD, SUB, MUL, DIV, MAX, POW, EQUAL, LESSEQ };
enum { EXP, LOG, SIGMOID, TANH, NEG, ABS, SWOOSH_L, SWOOSH_R };

#define MELS	80
#define CHUNK	32			/* new spectrum lines for each run: 320 ms */
#define LINES	45			/* lines it looks at; the last 13 come again next time */
#define MAXVEC	4096			/* longest row of weights */
#ifndef BEAM
#define BEAM	8
#endif
#define PIECES	160			/* longest sentence, in pieces of words */

static const struct head {
	char magic[4];
	int32_t version, size, arena, code, back, nback, out;
	int32_t toks, V, E, J, G, emb, conv, pw, ps, pb, jw, js, jb;
	int32_t in, frames;
} *H;
static const char *B;			/* the constants */
static float *A;			/* working memory */

/* ------------------------------------------------------------ products in whole numbers
 * Three values of 8 bits travel in one 64-bit number, 21 bits apart, so that one multiplication
 * does three products. After 64 of them a sum could leave its 21 bits and is taken out. */
typedef int64_t three;
static inline three pack(int a, int b, int c) { return a + (three)((uint64_t)(int64_t)b << 21) + (three)((uint64_t)(int64_t)c << 42); }
static inline void dot3(const int8_t *w, const three *x, int n, int32_t *y)
{
	int32_t a = 0, b = 0, c = 0;
	while (n > 0) {
		int m = n < 64 ? n : 64, i = 0;
		uint64_t s = 0;
		for (; i + 4 <= m; i += 4)
			s += (uint64_t)x[i] * (uint64_t)(int64_t)w[i] + (uint64_t)x[i + 1] * (uint64_t)(int64_t)w[i + 1] +
			     (uint64_t)x[i + 2] * (uint64_t)(int64_t)w[i + 2] + (uint64_t)x[i + 3] * (uint64_t)(int64_t)w[i + 3];
		for (; i < m; i++) s += (uint64_t)x[i] * (uint64_t)(int64_t)w[i];
		int64_t t = (int64_t)s, lo = (int64_t)(s << 43) >> 43;
		a += lo; t = (t - lo) >> 21;
		lo = (int64_t)((uint64_t)t << 43) >> 43;
		b += lo; c += (t - lo) >> 21;
		w += m; x += m; n -= m;
	}
	y[0] = a; y[1] = b; y[2] = c;
}
static inline int near(float v) { return (int)(v < 0 ? v - .5f : v + .5f); }
/* the largest size in x; returns the factor that brings x to -127 .. 127 */
static float factor(const float *x, int n)
{
	float top = 1e-9f;
	for (int i = 0; i < n; i++) { float v = fabsf(x[i]); if (v > top) top = v; }
	return 127 / top;
}

static void linear(float *y, const float *x, int n, int in, int out, const int8_t *w, const float *s, const float *b)
{
	static three p[MAXVEC];
	float f = factor(x, n * in);
	for (int r = 0; r < n; r += 3) {
		const float *x0 = x + r * in, *x1 = r + 1 < n ? x0 + in : x0, *x2 = r + 2 < n ? x1 + in : x0;
		for (int i = 0; i < in; i++) p[i] = pack(near(x0[i] * f), near(x1[i] * f), near(x2[i] * f));
		for (int o = 0; o < out; o++) {
			int32_t d[3]; float g = s[o] / f;
			dot3(w + o * in, p, in, d);
			for (int k = 0; k < 3 && r + k < n; k++) y[(r + k) * out + o] = d[k] * g + b[o];
		}
	}
}
static void convolution(float *y, const float *x, const int32_t *a)
{
	int own = a[0], ci = a[1], h = a[2], wd = a[3], co = a[4], oh = a[5], ow = a[6], kh = a[7], kw = a[8], sh = a[9], sw = a[10], ph = a[11], pw = a[12];
	const int8_t *w = (const int8_t *)(B + a[13]); const float *s = (const float *)(B + a[14]), *b = (const float *)(B + a[15]);
	static three p[MAXVEC];
	static int8_t *q; static int room;
	int cells = oh * ow, n = (own ? 1 : ci) * kh * kw, size = ci * h * wd;
	if (size > room) { free(q); q = malloc(room = size); if (!q) abort(); }
	float f = factor(x, size);
	for (int i = 0; i < size; i++) q[i] = near(x[i] * f);
	for (int g = 0; g < (own ? ci : 1); g++)
		for (int c = 0; c < cells; c += 3) {
			three *t = p;
			for (int j = 0; j < (own ? 1 : ci); j++) {
				const int8_t *z = q + (g + j) * h * wd;
				for (int u = 0; u < kh; u++) for (int v = 0; v < kw; v++) {
					int e[3] = { 0 };
					for (int k = 0; k < 3 && c + k < cells; k++) {
						int r = (c + k) / ow * sh - ph + u, l = (c + k) % ow * sw - pw + v;
						if (r >= 0 && r < h && l >= 0 && l < wd) e[k] = z[r * wd + l];
					}
					*t++ = pack(e[0], e[1], e[2]);
				}
			}
			for (int o = own ? g : 0; o < (own ? g + 1 : co); o++) {
				int32_t d[3];
				dot3(w + o * n, p, n, d);
				for (int k = 0; k < 3 && c + k < cells; k++) y[o * cells + c + k] = d[k] * (s[o] / f) + b[o];
			}
		}
}
static void matmul(float *y, const float *a, const float *b, int batch, int m, int k, int n)
{
	static three p[MAXVEC]; static int8_t q[MAXVEC];
	for (; batch--; a += m * k, b += k * n, y += m * n) {
		float fb = factor(b, k * n);
		for (int r = 0; r < m; r++) {		/* rows of a have their own factor: attention is peaky */
			float fa = factor(a + r * k, k);
			for (int i = 0; i < k; i++) q[i] = near(a[r * k + i] * fa);
			for (int c = 0; c < n; c += 3) {
				int c1 = c + 1 < n ? c + 1 : c, c2 = c + 2 < n ? c + 2 : c; int32_t d[3];
				for (int i = 0; i < k; i++) { const float *z = b + i * n; p[i] = pack(near(z[c] * fb), near(z[c1] * fb), near(z[c2] * fb)); }
				dot3(q, p, k, d);
				y[r * n + c] = d[0] / (fa * fb); y[r * n + c1] = c1 > c ? d[1] / (fa * fb) : y[r * n + c]; if (c2 > c) y[r * n + c2] = d[2] / (fa * fb);
			}
		}
	}
}

/* ------------------------------------------------------------ the other steps */
static float binary(int k, float a, float b)
{
	switch (k) {
	case ADD: return a + b;
	case SUB: return a - b;
	case MUL: return a * b;
	case DIV: return a / b;
	case MAX: return a > b ? a : b;
	case POW: return b == 2 ? a * a : b == .5f ? sqrtf(a) : powf(a, b);
	case EQUAL: return a == b;
	default: return a <= b;
	}
}
#define BY4(d, ...) for (int i0 = 0; i0 < (d)[0]; i0++) for (int i1 = 0; i1 < (d)[1]; i1++) for (int i2 = 0; i2 < (d)[2]; i2++) { __VA_ARGS__ }
#define AT(s) (i0 * (s)[0] + i1 * (s)[1] + i2 * (s)[2])

/* log(1 + e^x), from a table of 16 steps for each whole number */
static float soft[32 * 16 + 2];
static inline float softplus(float x)
{
	if (x >= 16) return x;
	if (x < -16) return 0;
	float p = (x + 16) * 16; int i = (int)p;
	return soft[i] + (soft[i + 1] - soft[i]) * (p - i);
}
static void unary(int k, float *y, const float *x, int n)
{
	for (int i = 0; i < n; i++)
		switch (k) {
		case EXP: y[i] = expf(x[i]); break;
		case LOG: y[i] = logf(x[i]); break;
		case SIGMOID: y[i] = 1 / (1 + expf(-x[i])); break;
		case TANH: y[i] = tanhf(x[i]); break;
		case NEG: y[i] = -x[i]; break;
		case ABS: y[i] = fabsf(x[i]); break;
		case SWOOSH_L: y[i] = softplus(x[i] - 4) - .08f * x[i] - .035f; break;
		case SWOOSH_R: y[i] = softplus(x[i] - 1) - .08f * x[i] - .313261687f; break;
		}
}

static inline float *at(int32_t v) { return v < 0 ? (float *)B + (-1 - v) : A + v; }
static void run(void)
{
	for (const int32_t *c = (const int32_t *)(B + H->code); *c != END; c += c[1]) {
		float *y = at(c[2]); const float *x = at(c[3]);
		const int32_t *a = c + 4;
		switch (*c) {
		case LINEAR: linear(y, x, a[0], a[1], a[2], (const int8_t *)B + a[3], (const float *)(B + a[4]), (const float *)(B + a[5])); break;
		case CONV: convolution(y, x, a); break;
		case MATMUL: matmul(y, x, at(a[0]), a[1], a[2], a[3], a[4]); break;
		case BIN: {
			const float *z = at(a[0]); const int32_t *d = a + 2, *s = a + 6, *t = a + 10; int n = d[3], s3 = s[3], t3 = t[3];
			BY4(d, const float *p = x + AT(s); const float *q = z + AT(t);
				if (a[1] == ADD) for (int i = 0; i < n; i++) y[i] = p[i * s3] + q[i * t3];
				else if (a[1] == MUL) for (int i = 0; i < n; i++) y[i] = p[i * s3] * q[i * t3];
				else if (a[1] == SUB) for (int i = 0; i < n; i++) y[i] = p[i * s3] - q[i * t3];
				else for (int i = 0; i < n; i++) y[i] = binary(a[1], p[i * s3], q[i * t3]);
				y += n;)
			break; }
		case UN: unary(a[0], y, x, a[1]); break;
		case COPY: {
			const int32_t *d = a + 2, *s = a + 6, *t = a + 10; int n = d[3], s3 = s[3], t3 = t[3];
			y += a[0]; x += a[1];
			BY4(d, float *p = y + AT(s); const float *q = x + AT(t);
				if (s3 == 1 && t3 == 1) memmove(p, q, n * sizeof *p); else for (int i = 0; i < n; i++) p[i * s3] = q[i * t3];)
			break; }
		case WHERE: {
			const float *p = at(a[0]), *q = at(a[1]); const int32_t *d = a + 2, *s = a + 6, *t = a + 10, *u = a + 14;
			BY4(d, for (int i = 0; i < d[3]; i++) *y++ = x[AT(s) + i * s[3]] != 0 ? p[AT(t) + i * t[3]] : q[AT(u) + i * u[3]];)
			break; }
		case SOFTMAX:
			for (int r = 0; r < a[0]; r++, x += a[1], y += a[1]) {
				float top = x[0], sum = 0;
				for (int i = 1; i < a[1]; i++) if (x[i] > top) top = x[i];
				for (int i = 0; i < a[1]; i++) { float v = x[i] - top; sum += y[i] = v < -20 ? 0 : expf(v); }
				for (int i = 0; i < a[1]; i++) y[i] /= sum;
			}
			break;
		case REDUCE: {
			const int32_t *d = a + 3, *s = a + 7, *t = a + 11; int n = a[2]; float f = a[0] ? 1.f / a[1] : 1;
			for (int i = 0; i < n; i++) y[i] = 0;
			BY4(d, for (int i = 0; i < d[3]; i++) y[AT(s) + i * s[3]] += x[AT(t) + i * t[3]];)
			for (int i = 0; i < n; i++) y[i] *= f;
			break; }
		}
	}
	const int32_t *b = (const int32_t *)(B + H->back);
	for (int i = 0; i < H->nback; i++, b += 3) memmove(A + b[1], A + b[0], b[2] * sizeof *A);
}

/* ------------------------------------------------------------ the sound spectrum
 * 80 bands between 20 and 7600 Hz, 25 ms of sound every 10 ms, as the model was trained. */
#define FFT	512
#define WIN	400
#define HOP	160
static float window[WIN], wr[FFT / 2], wi[FFT / 2], melw[FFT / 2];
static int16_t melb[FFT / 2];			/* the band whose rising side a frequency is on */

static float mel(float f) { return 1127 * logf(1 + f / 700); }
static void tables(void)
{
	for (int i = 0; i < WIN; i++) window[i] = powf(.5f - .5f * cosf(2 * (float)M_PI * i / (WIN - 1)), .85f);
	for (int i = 0; i < FFT / 2; i++) { wr[i] = cosf(2 * (float)M_PI * i / FFT); wi[i] = -sinf(2 * (float)M_PI * i / FFT); }
	float lo = mel(20), step = (mel(7600) - lo) / (MELS + 1);
	for (int i = 0; i < FFT / 2; i++) {
		float p = (mel(i * (float)SPEECH_RATE / FFT) - lo) / step;
		melb[i] = p < 0 || p >= MELS + 1 ? -1 : (int)p; melw[i] = p - (int)p;
	}
	for (int i = 0; i < (int)(sizeof soft / sizeof *soft); i++) soft[i] = log1pf(expf(i / 16.f - 16));
}
static void spectrum(const float *s, float *out)
{
	static float re[FFT], im[FFT];
	float mean = 0, band[MELS + 2] = { 0 };

	for (int i = 0; i < WIN; i++) mean += s[i];
	mean /= WIN;
	memset(re, 0, sizeof re); memset(im, 0, sizeof im);
	for (int i = 0; i < WIN; i++) {
		unsigned j = i, r = 0;
		for (int b = 0; b < 9; b++, j >>= 1) r = r << 1 | (j & 1);
		re[r] = ((s[i] - mean) - .97f * (s[i ? i - 1 : 0] - mean)) * window[i];
	}
	for (int n = 2; n <= FFT; n *= 2)
		for (int k = 0; k < n / 2; k++) {
			float c = wr[k * (FFT / n)], d = wi[k * (FFT / n)];
			for (int i = k; i < FFT; i += n) {
				int j = i + n / 2;
				float tr = re[j] * c - im[j] * d, ti = re[j] * d + im[j] * c;
				re[j] = re[i] - tr; im[j] = im[i] - ti; re[i] += tr; im[i] += ti;
			}
		}
	for (int i = 0; i < FFT / 2; i++) if (melb[i] >= 0) {
		float p = re[i] * re[i] + im[i] * im[i];
		band[melb[i] + 1] += p * melw[i]; band[melb[i]] += p * (1 - melw[i]);
	}
	for (int i = 0; i < MELS; i++) out[i] = logf(band[i + 1] > 1.1920929e-7f ? band[i + 1] : 1.1920929e-7f);
}

/* ------------------------------------------------------------ expected words
 * A tree of the pieces of all expected words. A sentence that walks down a branch gets `gain` for
 * each step, and pays it back when it leaves the branch before the word is complete. */
#define NODES	1500
static struct node { int16_t piece, child, next, end; float gain, sum; } node[NODES];
static int nodes = 1;

static const char *piece(int i) { return B + H->toks + i * 16; }
/* cuts a word (or several) into pieces as the model learned them: the likeliest way through */
static int cut(const char *w, int16_t *out, int room)
{
	char s[80]; int k = 0, n = 0; float top[81]; int16_t by[81];

	s[k++] = ' ';
	for (; *w && k < 78; w++) {
		char c = *w >= 'a' && *w <= 'z' ? *w - 32 : *w;
		if (c == ' ' && s[k - 1] == ' ') continue;
		if (c != ' ' && c != '\'' && (c < 'A' || c > 'Z')) return 0;
		s[k++] = c;
	}
	for (int i = 0; i <= k; i++) { top[i] = i ? -1e9f : 0; by[i] = -1; }
	for (int i = 0; i < k; i++) for (int p = 3; p < H->V; p++) {
		const char *t = piece(p); int m = strlen(t); float f;
		if (i + m > k || memcmp(t, s + i, m)) continue;
		memcpy(&f, t + 12, sizeof f);
		if (top[i] + f > top[i + m]) { top[i + m] = top[i] + f; by[i + m] = p; }
	}
	for (int i = k; i > 0; i -= strlen(piece(by[i]))) { if (by[i] < 0 || n == room) return 0; out[n++] = by[i]; }
	for (int i = 0; i < n / 2; i++) { int16_t t = out[i]; out[i] = out[n - 1 - i]; out[n - 1 - i] = t; }
	return n;
}
int speech_expect(const char *word, float gain)
{
	int16_t p[24]; int at = 0;
	if (!H) return -ENOENT;
	int n = cut(word, p, 24);
	if (!n) return -EINVAL;
	for (int i = 0; i < n; i++) {
		int c = node[at].child;
		while (c && node[c].piece != p[i]) c = node[c].next;
		if (!c) {
			if (nodes == NODES) return -ENOSPC;
			c = nodes++;
			node[c] = (struct node){ .piece = p[i], .next = node[at].child, .gain = gain, .sum = node[at].sum + gain };
			node[at].child = c;
		}
		at = c;
	}
	node[at].end = 1;
	return 0;
}
void speech_forget(void) { nodes = 1; memset(node, 0, sizeof *node); }
static int child(int at, int p)
{
	int c = node[at].child;
	while (c && node[c].piece != p) c = node[c].next;
	return c;
}
/* The step from place `at` with piece p; *paid: gains of the word so far that are not yet earned. */
static float walk(int *at, float *paid, int p)
{
	float g = 0;
	int c = child(*at, p);
	if (!c) { g -= *paid; *paid = 0; c = child(0, p); }
	if (c) { g += node[c].gain; *paid += node[c].gain; if (node[c].end) *paid = 0; }
	*at = c && (node[c].child || !node[c].end) ? c : 0;
	return g;
}

/* ------------------------------------------------------------ likely wording
 * speech.lm, made by ../../speech/wording.py: how likely a piece is after the three before it. */
static const uint32_t *lm_key; static const int8_t *lm_val; static uint32_t lm_size;
#ifndef LM_WEIGHT
#define LM_WEIGHT	.5f			/* how much wording counts against sound */
#define LM_BONUS	.2f			/* makes up for the price of every further piece */
#define OWN_WEIGHT	.4f
#endif
static const int8_t *group(const int *g, int n)
{
	uint32_t h = 0x811C9DC5;
	h = (h ^ n) * 0x01000193; h ^= h >> 15;
	for (int i = 0; i < n; i++) { h = (h ^ g[i]) * 0x01000193; h ^= h >> 15; }
	if (!h) h = 1;
	for (uint32_t i = h % lm_size; lm_key[i]; i = (i + 1) % lm_size) if (lm_key[i] == h) return lm_val + 2 * i;
	return NULL;
}
static float wording(const int16_t *p, int n, int k)		/* k = 0: the end of the sentence */
{
	int g[4], back = 0; const int8_t *v;
	if (!lm_size) return 0;
	for (int i = 0; i < 3; i++) g[i] = n - 3 + i >= 0 ? p[n - 3 + i] : 2;
	g[3] = k;
	for (int o = 4; o; o--) {
		if ((v = group(g + 4 - o, o))) return (back + v[0]) * .125f * LM_WEIGHT + LM_BONUS;
		if (o > 1 && (v = group(g + 4 - o, o - 1))) back += v[1];
	}
	return (back - 50) * .125f * LM_WEIGHT + LM_BONUS;
}
int speech_wording(const void *file, size_t size)
{
	const uint32_t *h = file;
	lm_size = 0;
	if (size < 16 || memcmp(h, "ASLM", 4) || h[1] != 1 || !h[2] || h[2] > 1u << 22 || h[2] & (h[2] - 1) || h[3] != 4 || size != 16 + 6ul * h[2]) return -ENOEXEC;
	for (uint32_t i = 0, used = 0; i < h[2]; i++) { used += h[4 + i] != 0; if (i == h[2] - 1 && used == h[2]) return -ENOEXEC; }	/* a full table would be searched for ever */
	lm_key = h + 4; lm_val = (const int8_t *)(lm_key + h[2]); lm_size = h[2];
	return 0;
}

/* ------------------------------------------------------------ search */
struct guess { int16_t p[PIECES]; int n, at, when; float score, paid; };
static struct guess beam[2][BEAM]; static int which, count;
static float sound[HOP * (CHUNK + 4) + WIN]; static int have;	/* sound that waits; starts at the next line's window */
static float lines[LINES][MELS]; static int nlines;
static int over;				/* the sentence is complete */
static int step;				/* results of the network so far, 40 ms each */
static float *logit;

/* What the network makes of the last two pieces. *own: how likely it finds each next piece without any
 * sound. That is the wording of its own lessons, and is taken off when our wording is added. */
static const float *context(int a, int b, const float **own)
{
	static struct { int a, b, used; float *v, *own; } keep[32]; static int clock_;
	int old = 0, V = H->V, E = H->E;
	for (int i = 0; i < 32; i++) {
		if (keep[i].v && keep[i].a == a && keep[i].b == b) { keep[i].used = ++clock_; *own = keep[i].own; return keep[i].v; }
		if (keep[i].used < keep[old].used) old = i;
	}
	static float *h;
	if (!h && !(h = malloc(E * sizeof *h))) abort();
	if (!keep[old].v && (!(keep[old].v = malloc(H->J * sizeof(float))) || !(keep[old].own = malloc(V * sizeof(float))))) abort();
	const float *emb = (const float *)(B + H->emb), *w = (const float *)(B + H->conv);
	int per = E / H->G;
	for (int o = 0; o < E; o++) {
		float s = 0;
		for (int j = 0; j < per; j++, w += 2) {
			int c = o / per * per + j;		/* as many groups as inputs for each */
			s += (a < 0 ? 0 : w[0] * emb[a * E + c]) + w[1] * emb[b * E + c];
		}
		h[o] = s > 0 ? s : 0;
	}
	linear(keep[old].v, h, 1, E, H->J, (const int8_t *)B + H->pw, (const float *)(B + H->ps), (const float *)(B + H->pb));
	float t[512], *l = keep[old].own, m, sum = 0;
	for (int k = 0; k < H->J; k++) t[k] = tanhf(keep[old].v[k]);
	linear(l, t, 1, H->J, V, (const int8_t *)B + H->jw, (const float *)(B + H->js), (const float *)(B + H->jb));
	m = l[3];
	for (int k = 3; k < V; k++) if (l[k] > m) m = l[k];
	for (int k = 3; k < V; k++) sum += expf(l[k] - m);
	m += logf(sum);
	for (int k = 3; k < V; k++) l[k] -= m;
	keep[old].a = a; keep[old].b = b; keep[old].used = ++clock_; *own = l;
	return keep[old].v;
}
static void search(const float *enc)
{
	struct { float s; int g, p; } top[2 * BEAM]; int nt = 0;
	struct guess *g = beam[which], *o = beam[which ^= 1];
	static float j[3 * BEAM * 512]; const float *own[BEAM];
	int V = H->V, J = H->J;

	for (int i = 0; i < count; i++) {
		const float *d = context(g[i].n > 1 ? g[i].p[g[i].n - 2] : g[i].n ? 0 : -1, g[i].n ? g[i].p[g[i].n - 1] : 0, &own[i]);
		for (int k = 0; k < J; k++) j[i * J + k] = tanhf(enc[k] + d[k]);
	}
	linear(logit, j, count, J, V, (const int8_t *)B + H->jw, (const float *)(B + H->js), (const float *)(B + H->jb));
	for (int i = 0; i < count; i++) {
		float *l = logit + i * V, m = l[0], sum = 0;
		for (int k = 1; k < V; k++) if (l[k] > m) m = l[k];
		for (int k = 0; k < V; k++) if (l[k] > m - 16) sum += expf(l[k] - m);
		float base = g[i].score - m - logf(sum);
		for (int k = 0; k < V; k++) {
			float s = base + l[k];
			if (l[k] < m - 12 && k) continue;
			if (k > 2 && nodes > 1) { int at = g[i].at; float paid = g[i].paid; s += walk(&at, &paid, k); }
			if (k > 2 && lm_size) s += wording(g[i].p, g[i].n, k) - OWN_WEIGHT * own[i][k];
			if (nt == 2 * BEAM && s <= top[nt - 1].s) continue;
			int q = nt < 2 * BEAM ? nt++ : nt - 1;
			for (; q && top[q - 1].s < s; q--) top[q] = top[q - 1];
			top[q].s = s; top[q].g = i; top[q].p = k;
		}
	}
	count = 0;
	for (int t = 0; t < nt; t++) {
		const struct guess *from = &g[top[t].g];
		int add = top[t].p > 2 && from->n < PIECES, n = from->n + add, i;
		for (i = 0; i < count; i++)
			if (o[i].n == n && !memcmp(o[i].p, from->p, from->n * sizeof *o->p) && (!add || o[i].p[n - 1] == top[t].p)) break;
		if (i < count) { float a = o[i].score, b = top[t].s; o[i].score = a > b ? a + log1pf(expf(b - a)) : b + log1pf(expf(a - b)); continue; }
		if (count == BEAM) continue;
		o[count] = *from; o[count].score = top[t].s;
		if (add) { o[count].p[n - 1] = top[t].p; o[count].n = n; o[count].when = step; walk(&o[count].at, &o[count].paid, top[t].p); }
		count++;
	}
	step++;
}

/* ------------------------------------------------------------ sound in, words out */
static void line(void)
{
	spectrum(sound, lines[nlines++]);
	have -= HOP; memmove(sound, sound + HOP, have * sizeof *sound);
	if (nlines < LINES) return;
	memcpy(A + H->in, lines, sizeof lines);
	run();
	for (int i = 0; i < H->frames; i++) search(A + H->out + i * H->J);
	nlines -= CHUNK; memmove(lines, lines + CHUNK, nlines * sizeof *lines);
}
void speech_start(void)
{
	if (!H) return;
	memset(A, 0, H->arena * sizeof *A);
	have = nlines = step = over = 0; count = 1; which = 0;
	memset(&beam[0][0], 0, sizeof beam[0][0]);
}
void speech_feed(const int16_t *pcm, int n)
{
	if (!H) return;
	for (int i = 0; i < n; i++) {
		if (!step && !nlines && have < 120) {		/* the first window begins 120 samples early: in a mirror */
			sound[119 - have] = sound[120 + have] = pcm[i] / 32768.f;
			if (++have == 120) have = 240;
			continue;
		}
		sound[have++] = pcm[i] / 32768.f;
		if (have >= WIN) line();
	}
}
void speech_end(void)
{
	static const int16_t none[HOP];
	for (int i = 0; i < 2 * CHUNK + 16; i++) { if (i > 50 && nlines == LINES - CHUNK) break; speech_feed(none, HOP); }
	over = 1;
}
static const struct guess *best(void)
{
	const struct guess *g = beam[which], *b = g; float top = -1e9f;
	for (int i = 0; i < count; i++) {
		float s = g[i].score - g[i].paid + (over ? wording(g[i].p, g[i].n, 0) : 0);
		if (s > top) { top = s; b = g + i; }
	}
	return b;
}
int speech_quiet_ms(void) { const struct guess *b = best(); return (step - (b->n ? b->when : 0)) * 40; }
int speech_text(char *out, size_t n)
{
	const struct guess *b = best(); size_t k = 0; int words = 0;
	for (int i = 0; i < b->n; i++)
		for (const char *c = piece(b->p[i]); *c && k + 1 < n; c++) {
			if (*c == ' ') { words++; if (!k) continue; }
			out[k++] = *c >= 'A' && *c <= 'Z' ? *c + 32 : *c;
		}
	if (n) out[k] = 0;
	return words;
}

int speech_init(const void *file, size_t size)
{
	const struct head *h = file;

	H = NULL;
	if (size < 96 || memcmp(h->magic, "ASPK", 4) || h->version != 1 || h->size != (int)(size - 96) || h->arena < 1 || h->arena > 1 << 22 || h->J > 512 || h->E > 1024)
		return -ENOEXEC;
	free(A); free(logit);
	A = calloc(h->arena, sizeof *A); logit = malloc(BEAM * h->V * sizeof *logit);
	if (!A || !logit) return -ENOMEM;
	H = h; B = (const char *)file + 96;
	tables();
	speech_start();
	return 0;
}

#ifndef SPEECH_NO_FILES
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#ifndef SPEECH_NET
#define SPEECH_NET "/lib/speech.net"
#endif
#ifndef SPEECH_LM
#define SPEECH_LM "/lib/speech.lm"
#endif
static int map(const char *path, int (*init)(const void *, size_t))
{
	struct stat s;
	int f = open(path, O_RDONLY | O_CLOEXEC), e = 0;

	if (f < 0) return -errno;
	void *p = MAP_FAILED;
	if (fstat(f, &s) || (p = mmap(NULL, s.st_size, PROT_READ, MAP_PRIVATE, f, 0)) == MAP_FAILED) e = -errno;
	else if ((e = init(p, s.st_size))) munmap(p, s.st_size);
	close(f);
	return e;
}
int speech_open(void) { map(SPEECH_LM, speech_wording); return map(SPEECH_NET, speech_init); }	/* works without the first */
#endif
