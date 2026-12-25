/* Pictures to JPEG with the chip's image block. */
#include <errno.h>
#include <fcntl.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include "aurora.h"
#include "aurora_uapi.h"

int image_jpeg(const uint16_t *px, int w, int h, int quality, void *out, size_t room)
{
	struct aurora_image_job j = { .src = (uintptr_t)px, .dst = (uintptr_t)out, .width = w, .height = h,
				      .shrink = 1, .quality = quality, .dst_size = room };
	int fd = open("/dev/aurora-image", O_RDWR), e = 0;

	if (fd < 0)
		return -errno;
	if (ioctl(fd, AURORA_IMAGE_RUN, &j))
		e = -errno;
	close(fd);
	return e ? e : (int)j.length;
}
