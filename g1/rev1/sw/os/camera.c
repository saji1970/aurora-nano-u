/* One frame from the camera through the standard V4L2 interface. */
#include <errno.h>
#include <fcntl.h>
#include <linux/videodev2.h>
#include <poll.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include "aurora.h"

int camera_grab(uint16_t *px)
{
	struct v4l2_format f = { .type = V4L2_BUF_TYPE_VIDEO_CAPTURE };
	struct v4l2_requestbuffers rb = { .count = 2, .type = f.type, .memory = V4L2_MEMORY_MMAP };
	int type = f.type, e = 0, streaming = 0;
	int fd = open("/dev/video0", O_RDWR);

	if (fd < 0)
		return -errno;
	if (ioctl(fd, VIDIOC_G_FMT, &f) || ioctl(fd, VIDIOC_REQBUFS, &rb)) { e = -errno; goto out; }
	if (f.fmt.pix.width != CAM_W || f.fmt.pix.height != CAM_H || f.fmt.pix.pixelformat != V4L2_PIX_FMT_RGB565) {
		e = -EINVAL;
		goto out;
	}
	for (unsigned i = 0; i < rb.count; i++) {
		struct v4l2_buffer b = { .index = i, .type = f.type, .memory = V4L2_MEMORY_MMAP };
		if (ioctl(fd, VIDIOC_QBUF, &b)) { e = -errno; goto out; }
	}
	if (ioctl(fd, VIDIOC_STREAMON, &type)) { e = -errno; goto out; }
	streaming = 1;
	struct pollfd p = { fd, POLLIN, 0 };
	if (poll(&p, 1, 2000) <= 0) { e = -ETIMEDOUT; goto out; }
	struct v4l2_buffer b = { .type = f.type, .memory = V4L2_MEMORY_MMAP };
	if (ioctl(fd, VIDIOC_DQBUF, &b)) { e = -errno; goto out; }
	if (b.flags & V4L2_BUF_FLAG_ERROR) { e = -EIO; goto out; }
	void *m = mmap(NULL, b.length, PROT_READ, MAP_SHARED, fd, b.m.offset);
	if (m == MAP_FAILED) { e = -errno; goto out; }
	memcpy(px, m, CAM_W * CAM_H * 2);
	munmap(m, b.length);
out:
	if (streaming)
		ioctl(fd, VIDIOC_STREAMOFF, &type);
	close(fd);
	return e;
}
