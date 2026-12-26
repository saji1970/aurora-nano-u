/* First and only program of the trial system: says what it runs on, checks the
 * NPU2 driver, asks the person detector about the camera pictures, switches off. */
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/stat.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <unistd.h>
#include "aurora_uapi.h"
#include "netfile.h"
#include "shrink.h"

static uint64_t clocks(void) { uint64_t v; asm volatile("rdcycle %0" : "=r"(v)); return v; }
static void show(const char *path)
{
	char b[2048]; int f = open(path, O_RDONLY), n;

	if (f < 0) { perror(path); return; }
	while ((n = read(f, b, sizeof b)) > 0) write(1, b, n);
	close(f);
}
static void *slurp(const char *path, size_t *n)
{
	struct stat s; int f = open(path, O_RDONLY);

	if (f < 0 || fstat(f, &s)) { perror(path); return NULL; }
	char *p = aligned_alloc(64, (s.st_size + 64) & ~63ul);
	for (*n = 0; *n < (size_t)s.st_size; ) { ssize_t r = read(f, p + *n, s.st_size - *n); if (r <= 0) return NULL; *n += r; }
	close(f);
	return p;
}
static int people(void)
{
	size_t nn, nc; int bad = 0, no, yes, label; char name[64];
	const struct netfile *n = slurp("/lib/person.net", &nn);
	const uint16_t *cam = slurp("/lib/camera.bin", &nc);
	FILE *want = fopen("/lib/expect.txt", "r");
	int npu = open("/dev/aurora-npu2", O_RDWR);

	if (!n || !cam || !want || npu < 0) { perror("/dev/aurora-npu2"); return 1; }
	struct aurora_npu2_net l = { .image = (uintptr_t)(n + 1), .image_bytes = n->image_bytes, .in_offset = n->in_offset,
				     .in_bytes = n->in_bytes, .out_offset = n->out_offset, .out_bytes = n->out_bytes };
	if (ioctl(npu, AURORA_NPU2_LOAD, &l)) { perror("load"); return 1; }
	for (; fscanf(want, "%d %d %d %63s", &no, &yes, &label, name) == 4; cam += 320 * 240) {
		static uint16_t small[96 * 96]; int8_t s[8];
		struct aurora_npu2_run r = { .in = (uintptr_t)small, .out = (uintptr_t)s };
		uint64_t t0 = clocks(); shrink_96(cam, small); uint64_t t1 = clocks();
		if (ioctl(npu, AURORA_NPU2_RUN, &r)) { perror("run"); return 1; }
		uint64_t t2 = clocks(); int ok = s[0] == no && s[1] == yes; bad += !ok;
		printf("%s: %s (%d %d), %s; clocks: shrink %lu, engine %u, engine with driver %lu\n", name,
		       s[1] > s[0] ? "person" : "no person", s[0], s[1], ok ? "same as TensorFlow Lite" : "WRONG",
		       t1 - t0, r.cycles, t2 - t1);
	}
	return bad;
}
int main(void)
{
	struct utsname u; int st;

	setvbuf(stdout, NULL, _IOLBF, 0);
	mount("proc", "/proc", "proc", 0, NULL); mount("dev", "/dev", "devtmpfs", 0, NULL);
	uname(&u); printf("\nAurora trial system: %s %s on %s\n", u.sysname, u.release, u.machine);
	show("/proc/cpuinfo");
	if (!fork()) { execl("/bin/npu2-check", "npu2-check", NULL); _exit(9); }
	wait(&st);
	int bad = people() + (st != 0);
	show("/proc/interrupts");
	printf("RESULT %s\n", bad ? "FAIL" : "PASS"); sync();
	reboot(RB_POWER_OFF);
	return 0;
}
