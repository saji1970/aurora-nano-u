/* Are there people in the camera picture, and where? The network runs on the
 * NPU2, on the whole picture; the CPU only groups the cells it marks. */
#include <errno.h>
#include <fcntl.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>
#include "aurora.h"
#include "aurora_uapi.h"
#include "../netfile.h"

#define NET	"/lib/person.net"
#define CELL	16
#define GW	(CAM_W / CELL)
#define GH	(CAM_H / CELL)

static int threshold;

static int load(void)
{
	static int npu = -1;			/* stays open: it holds the network */
	struct stat s;

	if (npu >= 0)
		return npu;
	int f = open(NET, O_RDONLY | O_CLOEXEC), e = 0;
	if (f < 0)
		return -errno;
	const struct netfile *n = MAP_FAILED;
	if (fstat(f, &s) || (n = mmap(NULL, s.st_size, PROT_READ, MAP_PRIVATE, f, 0)) == MAP_FAILED) { e = -errno; goto out; }
	if ((size_t)s.st_size < sizeof *n || memcmp(n->magic, "ANET", 4) || n->version != 2 ||
	    n->image_bytes > s.st_size - sizeof *n || n->in_bytes != CAM_W * CAM_H * 2 ||
	    n->grid_w != GW || n->grid_h != GH || n->out_bytes != GW * GH * 8) { e = -ENOEXEC; goto out; }
	struct aurora_npu2_net l = { .image = (uintptr_t)(n + 1), .image_bytes = n->image_bytes,
				     .in_offset = n->in_offset, .in_bytes = n->in_bytes,
				     .out_offset = n->out_offset, .out_bytes = n->out_bytes, .scratch_bytes = n->scratch_bytes };
	threshold = n->threshold;
	npu = open("/dev/aurora-npu2", O_RDWR | O_CLOEXEC);
	if (npu < 0) { e = -errno; goto out; }
	if (ioctl(npu, AURORA_NPU2_LOAD, &l)) { e = -errno; close(npu); npu = -1; }
out:
	if (n != MAP_FAILED)
		munmap((void *)n, s.st_size);
	close(f);
	return e ? e : npu;
}

/* Joins marked cell i and its marked neighbours into box b and unmarks them. */
static int join(uint8_t *mark, int i, struct box *b)
{
	static int todo[GW * GH];
	int n = 0, count = 0;

	*b = (struct box){ GW, GH, -1, -1 };
	mark[i] = 0; todo[n++] = i;
	while (n) {
		int c = todo[--n], x = c % GW, y = c / GW;
		count++;
		if (x < b->x0) b->x0 = x;
		if (x > b->x1) b->x1 = x;
		if (y < b->y0) b->y0 = y;
		if (y > b->y1) b->y1 = y;
		for (int v = y > 0 ? y - 1 : 0; v <= y + 1 && v < GH; v++)
			for (int u = x > 0 ? x - 1 : 0; u <= x + 1 && u < GW; u++)
				if (mark[v * GW + u]) { mark[v * GW + u] = 0; todo[n++] = v * GW + u; }
	}
	return count;
}

int person_in_view(const uint16_t *px, struct person *p)
{
	static int8_t out[GW * GH][8];
	uint8_t mark[GW * GH];
	int size[MAX_BOX], n = 0, npu = load();
	struct aurora_npu2_run r = { .in = (uintptr_t)px, .out = (uintptr_t)out };

	if (npu < 0)
		return npu;
	if (ioctl(npu, AURORA_NPU2_RUN, &r))
		return -errno;
	*p = (struct person){ .best = -128, .threshold = threshold, .clocks = r.cycles };
	for (int i = 0; i < GW * GH; i++) {
		mark[i] = out[i][0] >= threshold;
		if (out[i][0] > p->best) p->best = out[i][0];
	}
	for (int i = 0; i < GW * GH; i++) {
		struct box b;
		if (!mark[i])
			continue;
		int c = join(mark, i, &b), k = n < MAX_BOX ? n++ : MAX_BOX;
		for (; k > 0 && size[k - 1] < c; k--)		/* largest first */
			if (k < MAX_BOX) { size[k] = size[k - 1]; p->at[k] = p->at[k - 1]; }
		if (k == MAX_BOX)
			continue;
		/* the network marks the middle 60 % of a person */
		int w = (b.x1 - b.x0 + 1) * CELL, h = (b.y1 - b.y0 + 1) * CELL;
		b = (struct box){ b.x0 * CELL - w / 3, b.y0 * CELL - h / 3, b.x0 * CELL + w + w / 3 - 1, b.y0 * CELL + h + h / 3 - 1 };
		if (b.x0 < 0) b.x0 = 0;
		if (b.y0 < 0) b.y0 = 0;
		if (b.x1 >= CAM_W) b.x1 = CAM_W - 1;
		if (b.y1 >= CAM_H) b.y1 = CAM_H - 1;
		size[k] = c; p->at[k] = b;
	}
	return n;
}
