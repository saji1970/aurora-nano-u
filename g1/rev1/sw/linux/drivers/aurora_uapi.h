/* SPDX-License-Identifier: GPL-2.0 WITH Linux-syscall-note */
/* User-space interface of the Aurora NPU and image drivers. */
#ifndef AURORA_UAPI_H
#define AURORA_UAPI_H
#include <linux/ioctl.h>
#include <linux/types.h>

/* y = W x: up to 32 rows by 64 columns of INT8 (1024 weight bytes in all). */
struct aurora_npu_job {
	__s8  w[1024];		/* row-major, each row cols bytes */
	__s8  x[64];
	__u32 rows;		/* 1..32 */
	__u32 cols;		/* 8..64, multiple of 8 */
	__u32 shift;		/* right shift for the INT8 result, 0..31 */
	__u32 relu;		/* 0 or 1 */
	__s32 acc[32];		/* out: full-precision sums */
	__s8  y[32];		/* out: shifted, saturated */
};
#define AURORA_NPU_RUN _IOWR('N', 1, struct aurora_npu_job)

/* /dev/aurora-image: shrink an RGB565 picture; the result is RGB565 or a JPEG file. */
struct aurora_image_job {
	__u64 src;		/* RGB565 rows without gaps */
	__u64 dst;
	__u32 width;		/* multiple of 16 x shrink, up to 4096 */
	__u32 height;		/* multiple of shrink, up to 4096 */
	__u32 shrink;		/* 1, 2, 4 or 8 */
	__u32 quality;		/* 0: RGB565; 1..100: JPEG */
	__u32 dst_size;		/* room at dst, bytes; ENOSPC if it is too little */
	__u32 length;		/* out: bytes written */
};
#define AURORA_IMAGE_RUN _IOWR('I', 1, struct aurora_image_job)

/* /dev/aurora-npu2: load a network once, then run it on one input after another. */
struct aurora_npu2_net {
	__u64 image;		/* commands, ending with "end", then weights */
	__u32 image_bytes;
	__u32 in_offset;	/* offsets as used in the commands, from the start of the image; */
	__u32 in_bytes;		/* the input lies behind the image, the output behind the input */
	__u32 out_offset;
	__u32 out_bytes;	/* multiple of 8 */
	__u32 scratch_bytes;	/* behind the output; the commands may write there too */
};
struct aurora_npu2_run {
	__u64 in;
	__u64 out;
	__u32 cycles;		/* out: clocks of the run */
	__u32 active;		/* out: clocks in which the multipliers worked */
};
#define AURORA_NPU2_LOAD _IOW('N', 2, struct aurora_npu2_net)
#define AURORA_NPU2_RUN  _IOWR('N', 3, struct aurora_npu2_run)
#endif
