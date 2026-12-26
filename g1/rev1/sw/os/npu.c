/* Colour finder on the Aurora-Nano NPU.
 *
 * The frame is cut into 20 x 20 tiles; each tile's mean colour goes through a
 * small linear layer on the NPU (one output per colour), and the largest
 * connected group of tiles over the threshold is the answer. The weights are
 * set by hand: this shows camera, driver and NPU working together, it is not a
 * trained person or object detector. */
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include "aurora.h"
#include "aurora_uapi.h"

#define T  20
#define TX (CAM_W / T)
#define TY (CAM_H / T)

static const char *names[] = { "red", "green", "blue", "yellow" };
static const int8_t weights[4][8] = {		/* R, G, B (0..127), 1 */
	{ 2, -1, -1, 0 }, { -1, 2, -1, 0 }, { -1, -1, 2, 0 }, { 1, 1, -2, 0 },
};
#define THRESHOLD 70

#ifndef AURORA_EMULATOR			/* there: sw/emulator/blocks.c */
int npu_open(void) { int fd = open("/dev/aurora-npu", O_RDWR); return fd < 0 ? -errno : fd; }
void npu_close(int fd) { close(fd); }
int npu_run(int fd, struct aurora_npu_job *job) { return ioctl(fd, AURORA_NPU_RUN, job) ? -errno : 0; }
#endif

int npu_colour_known(const char *w)
{
	for (int i = 0; i < 4; i++)
		if (!strcmp(w, names[i])) return 1;
	return 0;
}

int npu_find_colour(const uint16_t *px, const char *colour, struct box *b)
{
	static struct aurora_npu_job job;
	uint8_t hit[TY][TX] = { 0 };
	int c = 0, best = 0;

	while (c < 4 && strcmp(colour, names[c])) c++;
	if (c == 4)
		return -EINVAL;
	int fd = npu_open(), e;
	if (fd < 0)
		return fd;
	for (int ty = 0; ty < TY; ty++)
		for (int tx = 0; tx < TX; tx++) {
			unsigned r = 0, g = 0, bl = 0;
			for (int y = 0; y < T; y += 2)
				for (int x = 0; x < T; x += 2) {
					uint16_t p = px[(ty * T + y) * CAM_W + tx * T + x];
					r += p >> 11; g += p >> 5 & 63; bl += p & 31;
				}
			memset(&job, 0, sizeof job);
			memcpy(job.w, weights, sizeof weights);
			job.rows = 4; job.cols = 8;
			job.x[0] = r * 4 / 100; job.x[1] = g * 2 / 100; job.x[2] = bl * 4 / 100; job.x[3] = 1;
			if ((e = npu_run(fd, &job))) { npu_close(fd); return e; }
			hit[ty][tx] = job.acc[c] > THRESHOLD;
		}
	npu_close(fd);

	/* largest 4-connected group; every tile is pushed at most once */
	for (int i = 0; i < TX * TY; i++) {
		if (hit[i / TX][i % TX] != 1) continue;
		int stack[TX * TY], n = 0, size = 0;
		struct box q = { TX, TY, 0, 0 };
		stack[n++] = i; hit[i / TX][i % TX] = 2;
		while (n) {
			int k = stack[--n], x = k % TX, y = k / TX;
			size++;
			if (x < q.x0) q.x0 = x;
			if (y < q.y0) q.y0 = y;
			if (x > q.x1) q.x1 = x;
			if (y > q.y1) q.y1 = y;
			const int nx[4] = { x - 1, x + 1, x, x }, ny[4] = { y, y, y - 1, y + 1 };
			for (int d = 0; d < 4; d++)
				if (nx[d] >= 0 && nx[d] < TX && ny[d] >= 0 && ny[d] < TY && hit[ny[d]][nx[d]] == 1) {
					hit[ny[d]][nx[d]] = 2;
					stack[n++] = ny[d] * TX + nx[d];
				}
		}
		if (size > best) {
			best = size;
			*b = (struct box){ q.x0 * T, q.y0 * T, (q.x1 + 1) * T - 1, (q.y1 + 1) * T - 1 };
		}
	}
	return best > 0;
}

int npu_selftest(void)
{
	static struct aurora_npu_job job;
	uint32_t s = 7;
	int bad = 0, e, fd = npu_open();

	if (fd < 0)
		return fd;
	for (int i = 0; i < 1024; i++) job.w[i] = (s = s * 1103515245 + 12345) >> 16;
	for (int i = 0; i < 32; i++) job.x[i] = (s = s * 1103515245 + 12345) >> 16;
	job.rows = 32; job.cols = 32;
	e = npu_run(fd, &job);
	npu_close(fd);
	if (e) return e;
	for (int i = 0; i < 32; i++) {
		int y = 0;
		for (int j = 0; j < 32; j++) y += job.w[32 * i + j] * job.x[j];
		bad += y != job.acc[i];
	}
	return bad;
}
