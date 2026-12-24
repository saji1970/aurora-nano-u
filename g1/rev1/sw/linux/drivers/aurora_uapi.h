/* SPDX-License-Identifier: GPL-2.0 WITH Linux-syscall-note */
/* User-space interface of the Aurora NPU driver (/dev/aurora-npu). */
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
#endif
