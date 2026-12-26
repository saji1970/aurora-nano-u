/* Buttons and I2C, both on the chip's GPIO pins through Linux's own drivers
 * (gpio-keys, i2c-gpio). */
#include <errno.h>
#include <fcntl.h>
#include <linux/i2c.h>
#include <linux/i2c-dev.h>
#include <linux/input.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>
#include "aurora.h"

int buttons_open(void) { return open("/dev/input/event0", O_RDONLY | O_CLOEXEC); }

/* A press says a line, as if it was spoken. NULL: nothing to do. */
const char *button_line(int fd, int asked)
{
	struct input_event e;

	if (read(fd, &e, sizeof e) != sizeof e || e.type != EV_KEY || e.value != 1)
		return NULL;
	switch (e.code) {
	case KEY_ENTER: return asked ? "yes" : "take a photo";
	case KEY_BACK:  return asked ? "no" : NULL;
	case KEY_HOME:  return "status";
	case KEY_POWER: return "power off";
	}
	return NULL;
}

/* One register of a device on the I2C bus of touchpad, motion sensor and power chip. */
static int i2c_reg(int addr, uint8_t reg)
{
	uint8_t v;
	struct i2c_msg m[2] = { { .addr = addr, .len = 1, .buf = &reg }, { .addr = addr, .flags = I2C_M_RD, .len = 1, .buf = &v } };
	struct i2c_rdwr_ioctl_data x = { m, 2 };
	int f = open("/dev/i2c-1", O_RDWR | O_CLOEXEC);

	if (f < 0)
		return -errno;
	int e = ioctl(f, I2C_RDWR, &x) == 2 ? v : -errno;
	close(f);
	return e;
}

/* LSM6DSV16X: address 0x6A, WHO_AM_I (0x0F) reads 0x70 */
int motion_sensor(void)
{
	int v = i2c_reg(0x6A, 0x0F);
	return v < 0 ? v : v == 0x70 ? 0 : -ENODEV;
}
