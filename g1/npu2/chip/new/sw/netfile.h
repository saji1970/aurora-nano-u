/* A network for the NPU2 as a file: this header, then commands and weights.
 * Written by g1/npu2/chip/tools/make_net.py. All offsets count from the start of
 * the commands. */
#ifndef NETFILE_H
#define NETFILE_H
#include <stdint.h>
struct netfile {
	char     magic[4];		/* "ANET" */
	uint32_t version;		/* 1 */
	uint32_t image_bytes, in_offset, in_bytes, out_offset, out_bytes;
	uint32_t reserved[9];
};
#endif
