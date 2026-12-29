/* Stand-ins for the chip's camera, NPU and image block, for Aurora OS in QEMU.
 * They have the same interfaces as camera.c, image.c and the NPU driver, but run
 * on the CPU: results are the same kind, speed says nothing about the chip. */
#include <errno.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include "../os/aurora.h"
#include "../jpeg.h"
#include "aurora_uapi.h"

/* The street scene of the chip's test bench; the figure walks with the clock. */
int camera_grab(uint16_t *px)
{
	struct timespec t;

	clock_gettime(CLOCK_MONOTONIC, &t);
	int man = 60 + (int)(t.tv_sec * 24 % 180);
	for (int j = 0; j < CAM_H; j++)
		for (int i = 0; i < CAM_W; i++) {
			int r, g, b, dx = i - man, dy = j - 105;
			if (j < 110) { r = 120 + j / 2; g = 160 + j / 2; b = 215; }
			else {
				r = g = b = 70 + (j - 110) / 4;
				if (abs(i - 160) < 2 + (j - 110) / 20 && (j / 12) & 1) r = g = b = 220;
			}
			if (i < 70 && j > 40 && j < 150) {
				r = 150; g = 105; b = 85;
				if ((i / 10) % 2 && (j / 14) % 2) { r = 240; g = 215; b = 120; }
			}
			if (i > 245 && j > 60 && j < 150) {
				r = 95; g = 110; b = 130;
				if ((i / 9) % 2 && (j / 11) % 2) { r = 60; g = 75; b = 95; }
			}
			if (dx * dx + dy * dy < 81) { r = 225; g = 180; b = 150; }
			if (abs(dx) < 11 && j >= 114 && j < 155) { r = 200; g = 50; b = 45; }
			if (j >= 155 && j < 192 && (abs(dx - 5) < 4 || abs(dx + 5) < 4)) { r = 35; g = 40; b = 70; }
			px[j * CAM_W + i] = r >> 3 << 11 | g >> 2 << 5 | b >> 3;
		}
	return 0;
}

/* Stands in for the person detector: the figure above is the only one with a shirt of that red. */
int person_in_view(const uint16_t *px, struct person *p)
{
	struct box b = { CAM_W, 96, -1, 191 };

	for (int i = 0; i < CAM_W; i++)
		if (px[130 * CAM_W + i] == (200 >> 3 << 11 | 50 >> 2 << 5 | 45 >> 3)) { if (i < b.x0) b.x0 = i; b.x1 = i; }
	*p = (struct person){ .best = b.x1 < 0 ? -128 : 127, .threshold = 52 };
	p->at[0] = b;
	return b.x1 >= 0;
}

int npu_open(void) { return 0; }
void npu_close(int fd) { (void)fd; }
int npu_run(int fd, struct aurora_npu_job *j)
{
	(void)fd;
	for (unsigned i = 0; i < j->rows; i++) {
		int s = 0;
		for (unsigned k = 0; k < j->cols; k++) s += j->w[i * j->cols + k] * j->x[k];
		j->acc[i] = s;
		s >>= j->shift;
		j->y[i] = s > 127 ? 127 : s < (j->relu ? 0 : -128) ? (j->relu ? 0 : -128) : s;
	}
	return 0;
}

/* baseline JPEG, 4:2:0, standard Huffman tables, as the image block makes it */
struct code { uint16_t bits; uint8_t len; };
static struct code codes[4][256];		/* DC, AC of luminance, then of chrominance */
static uint8_t *out, *end;
static uint32_t acc;
static int nacc;

static void make_codes(void)
{
	const uint8_t *p = jpeg_huff;
	for (int t = 0; t < 4; t++) {
		const uint8_t *count = p + 5, *sym = p + 21;
		unsigned c = 0;
		for (int l = 1; l <= 16; l++, c <<= 1)
			for (int n = 0; n < count[l - 1]; n++) codes[t][*sym++] = (struct code){ c++, l };
		p = sym;
	}
}
static void put(uint32_t v, int n)
{
	while (n--) {
		acc = acc << 1 | (v >> n & 1);
		if (++nacc == 8) {
			if (out < end) *out++ = acc;
			if ((acc & 255) == 255 && out < end) *out++ = 0;
			acc = nacc = 0;
		}
	}
}
static void put_value(const struct code *t, int run, int v)
{
	int n = 0;
	for (int a = abs(v); a; a >>= 1) n++;
	put(t[run << 4 | n].bits, t[run << 4 | n].len);
	put(v < 0 ? v + (1 << n) - 1 : v, n);
}
static void block(const float *s, int stride, int chroma, int quality, int *dc)
{
	static float c[8][8];
	float t[8][8];
	int q[64], run = 0;

	if (!c[0][0])
		for (int u = 0; u < 8; u++)
			for (int x = 0; x < 8; x++) c[u][x] = cosf((2 * x + 1) * u * (float)M_PI / 16) * (u ? 0.5f : 0.35355339f);
	for (int y = 0; y < 8; y++)
		for (int u = 0; u < 8; u++) {
			t[y][u] = 0;
			for (int x = 0; x < 8; x++) t[y][u] += (s[y * stride + x] - 128) * c[u][x];
		}
	for (int v = 0; v < 8; v++)
		for (int u = 0; u < 8; u++) {
			float a = 0;
			for (int y = 0; y < 8; y++) a += t[y][u] * c[v][y];
			q[v * 8 + u] = lrintf(a / jpeg_step(chroma, v * 8 + u, quality));
		}
	put_value(codes[2 * chroma], 0, q[0] - *dc);
	*dc = q[0];
	const struct code *ac = codes[2 * chroma + 1];
	for (int i = 1; i < 64; i++) {
		int v = q[jpeg_zigzag[i]];
		if (!v) { run++; continue; }
		for (; run > 15; run -= 16) put(ac[0xF0].bits, ac[0xF0].len);
		put_value(ac, run, v);
		run = 0;
	}
	if (run) put(ac[0].bits, ac[0].len);
}

int image_jpeg(const uint16_t *px, int w, int h, int quality, void *dst, size_t room)
{
	int dc[3] = { 0 };

	if (w % 16 || quality < 1 || quality > 100) return -EINVAL;
	if (room < JPEG_HEADER + 2) return -ENOSPC;
	if (!codes[0][0].len) make_codes();
	jpeg_header(dst, w, h, quality);
	out = (uint8_t *)dst + JPEG_HEADER; end = (uint8_t *)dst + room - 2;
	acc = nacc = 0;
	for (int my = 0; my < h; my += 16)
		for (int mx = 0; mx < w; mx += 16) {
			float y[256], cb[64] = { 0 }, cr[64] = { 0 };
			for (int j = 0; j < 16; j++)
				for (int i = 0; i < 16; i++) {
					uint16_t p = px[(my + j < h ? my + j : h - 1) * w + mx + i];
					float r = (p >> 11) * 255 / 31.f, g = (p >> 5 & 63) * 255 / 63.f, b = (p & 31) * 255 / 31.f;
					int k = j / 2 * 8 + i / 2;
					y[j * 16 + i] = 0.299f * r + 0.587f * g + 0.114f * b;
					cb[k] += (128 - 0.168736f * r - 0.331264f * g + 0.5f * b) / 4;
					cr[k] += (128 + 0.5f * r - 0.418688f * g - 0.081312f * b) / 4;
				}
			for (int k = 0; k < 4; k++) block(y + (k >> 1) * 128 + (k & 1) * 8, 16, 0, quality, &dc[0]);
			block(cb, 8, 1, quality, &dc[1]);
			block(cr, 8, 1, quality, &dc[2]);
		}
	if (nacc) put(0x7F, 8 - nacc);
	if (out >= end) return -ENOSPC;
	*out++ = 0xFF; *out++ = 0xD9;
	return out - (uint8_t *)dst;
}
