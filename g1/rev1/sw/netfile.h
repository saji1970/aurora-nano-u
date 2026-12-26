/* A network for the NPU2 as a file: this header, then commands and weights.
 * Written by g1/npu2/chip/tools/make_net.py. All offsets count from the start of
 * the commands.
 *
 * The person detector takes a whole camera picture and gives one score per cell of
 * 16 x 16 pixels: byte 0 of each 8-byte word, row after row. */
#ifndef NETFILE_H
#define NETFILE_H
#include <stdint.h>
struct netfile {
	char     magic[4];		/* "ANET" */
	uint32_t version;		/* 2 */
	uint32_t image_bytes, in_offset, in_bytes, out_offset, out_bytes;
	uint32_t scratch_bytes;		/* RAM behind the output that the network works in */
	uint32_t grid_w, grid_h;
	int32_t  threshold;		/* a score from here on means "person" */
	uint32_t reserved[5];
};
#endif
