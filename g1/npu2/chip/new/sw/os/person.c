/* Is there a person in the camera picture? The person detector of the MLPerf
 * Tiny benchmark runs on the NPU2; the CPU only shrinks the picture. */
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
#include "../shrink.h"

#define NET "/lib/person.net"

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
	if ((size_t)s.st_size < sizeof *n || memcmp(n->magic, "ANET", 4) || n->version != 1 ||
	    n->image_bytes > s.st_size - sizeof *n || n->in_bytes != 96 * 96 * 2 || n->out_bytes != 8) { e = -ENOEXEC; goto out; }
	struct aurora_npu2_net l = { .image = (uintptr_t)(n + 1), .image_bytes = n->image_bytes,
				     .in_offset = n->in_offset, .in_bytes = n->in_bytes,
				     .out_offset = n->out_offset, .out_bytes = n->out_bytes };
	npu = open("/dev/aurora-npu2", O_RDWR | O_CLOEXEC);
	if (npu < 0) { e = -errno; goto out; }
	if (ioctl(npu, AURORA_NPU2_LOAD, &l)) { e = -errno; close(npu); npu = -1; }
out:
	if (n != MAP_FAILED)
		munmap((void *)n, s.st_size);
	close(f);
	return e ? e : npu;
}

int person_in_view(const uint16_t *px, struct person *p)
{
	static uint16_t small[96 * 96];
	int8_t score[8];
	struct aurora_npu2_run r = { .in = (uintptr_t)small, .out = (uintptr_t)score };
	int npu = load();

	if (npu < 0)
		return npu;
	shrink_96(px, small);
	if (ioctl(npu, AURORA_NPU2_RUN, &r))
		return -errno;
	p->no = score[0]; p->yes = score[1]; p->clocks = r.cycles;
	return p->yes > p->no;
}
