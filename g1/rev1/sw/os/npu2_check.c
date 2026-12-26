/* Does the NPU2 driver refuse command lists that would let the engine touch
 * memory outside its own buffer? Run from the shell: npu2-check */
#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include "aurora_uapi.h"

/* image 256 bytes, input at 256 (64 bytes), output at 320 (64 bytes) */
static uint64_t c[4][8];
static int fd, bad;

static void try(const char *what, int want, struct aurora_npu2_net n)
{
	int e = ioctl(fd, AURORA_NPU2_LOAD, &n) ? errno : 0;
	int ok = e == want;

	bad += !ok;
	printf("%s: %s, %s\n", ok ? "ok  " : "FAIL", what, e ? strerror(e) : "accepted");
}

int main(void)
{
	const struct aurora_npu2_net n = { .image = (uintptr_t)c, .image_bytes = 256, .in_offset = 256, .in_bytes = 64,
					   .out_offset = 320, .out_bytes = 64 };
	struct aurora_npu2_net m;
	uint64_t in[8], out[8] = { 0 };
	struct aurora_npu2_run r = { .in = (uintptr_t)in, .out = (uintptr_t)out };

	fd = open("/dev/aurora-npu2", O_RDWR);
	if (fd < 0) { perror("/dev/aurora-npu2"); return 1; }
	errno = 0;
	if (!ioctl(fd, AURORA_NPU2_RUN, &r) || errno != ENODATA) { bad++; puts("FAIL: run without a network"); }

	/* load 8 words, store them, end: a copy */
	c[0][0] = 1; c[0][4] = 256; c[0][5] = 8;
	c[1][0] = 2; c[1][4] = 320; c[1][5] = 8;
	try("a correct list", 0, n);
	for (int i = 0; i < 8; i++) in[i] = 0x0123456789ABCDEFull * (i + 1);
	int same = !ioctl(fd, AURORA_NPU2_RUN, &r) && !memcmp(in, out, sizeof in);
	bad += !same;
	printf("%s: its result\n", same ? "ok  " : "FAIL");

	c[1][4] = 328;           try("store behind the output", EINVAL, n);
	c[1][4] = 0;             try("store over the commands", EINVAL, n);
	c[1][4] = 0x80000000;    try("store to a RAM address", EINVAL, n);
	c[1][4] = -64ull;        try("store before the buffer", EINVAL, n);
	c[1][4] = 320; c[0][4] = 1 << 21; try("load from outside", EINVAL, n);
	c[0][4] = 256; c[2][0] = 3 | 1ull << 40 | 1ull << 44; c[2][1] = 1ull << 32 | 1ull << 48; c[2][2] = 1 | 1 << 8; c[2][4] = 128;
	try("weights behind the image", EINVAL, n);
	c[2][0] = 9;             try("unknown command", EINVAL, n);
	c[2][0] = 1; c[2][4] = 256; c[2][5] = 8; memcpy(c[3], c[2], 64); try("list without an end", EINVAL, n);
	memset(c[2], 0, 64);
	m = n; m.out_bytes = 1 << 30; try("a buffer that is too large", EINVAL, m);
	m = n; m.scratch_bytes = 0xFFFFFF00; try("scratch memory that is too large", EINVAL, m);
	m = n; m.out_offset = 256;    try("output over the input", EINVAL, m);
	m = n; m.image = 16;          try("a bad pointer", EFAULT, m);
	puts(bad ? "npu2-check: FAIL" : "npu2-check: all correct");
	return bad != 0;
}
