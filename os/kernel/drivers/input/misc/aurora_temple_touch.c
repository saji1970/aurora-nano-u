// SPDX-License-Identifier: GPL-2.0
/*
 * Aurora glasses temple touchpad.
 *
 * A capacitive slider along the right temple, read over I2C. The driver turns
 * finger position into key events (see aurora-temple-touch.kl): Android then
 * navigates by focus, like a TV remote, so ordinary apps work without touch.
 *
 * Register map: written for a 1-D slider controller that streams reports
 * while touched and raises RDY on each one (Azoteq IQS7222-class parts work
 * this way). The offsets below are placeholders until the part is chosen in
 * EVT; only aurora_tt_read() depends on them.
 */
#include <linux/i2c.h>
#include <linux/input.h>
#include <linux/interrupt.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/gpio/consumer.h>
#include <linux/delay.h>
#include <linux/mutex.h>
#include <linux/version.h>
#include "aurora_touch_gesture.h"

#define AURORA_TT_REG_STATUS	0x00	/* bit0: touch, bits[2:1]: fingers - 1 */
#define AURORA_TT_REG_POS	0x01	/* u16 big endian, 0..0xffff across the pad */
#define AURORA_TT_REG_CTRL	0x10	/* bit0: stream while touched */

#define KEY_COUNT 5

struct aurora_tt {
	struct i2c_client *client;
	struct input_dev *input;
	struct gpio_desc *reset;
	struct aurora_gesture_state gs;
	struct mutex lock;
	u32 pad_length_um;
};

static const unsigned int aurora_tt_keys[] = { KEY_RIGHT, KEY_LEFT, KEY_ENTER, KEY_BACK, KEY_ASSISTANT };

static unsigned int gesture_key(enum aurora_gesture g)
{
	switch (g) {
	case AG_NEXT:   return KEY_RIGHT;
	case AG_PREV:   return KEY_LEFT;
	case AG_SELECT: return KEY_ENTER;
	case AG_BACK:   return KEY_BACK;
	case AG_ASSIST: return KEY_ASSISTANT;
	default:        return 0;
	}
}

static int aurora_tt_read(struct aurora_tt *tt, int *fingers, s32 *x_um)
{
	u8 buf[3];
	int ret = i2c_smbus_read_i2c_block_data(tt->client, AURORA_TT_REG_STATUS, sizeof(buf), buf);

	if (ret < 0)
		return ret;
	if (ret != sizeof(buf))
		return -EIO;
	*fingers = (buf[0] & 1) ? ((buf[0] >> 1) & 3) + 1 : 0;
	*x_um = (s32)(((u64)((buf[1] << 8) | buf[2]) * tt->pad_length_um) >> 16);
	return 0;
}

static irqreturn_t aurora_tt_irq(int irq, void *data)
{
	struct aurora_tt *tt = data;
	enum aurora_gesture out[4];
	int fingers, n, i;
	s32 x;

	if (aurora_tt_read(tt, &fingers, &x))
		return IRQ_HANDLED;

	mutex_lock(&tt->lock);
	n = aurora_gesture_feed(&tt->gs, jiffies_to_msecs(jiffies), fingers, x, out);
	mutex_unlock(&tt->lock);

	for (i = 0; i < n; i++) {
		unsigned int key = gesture_key(out[i]);

		if (!key)
			continue;
		input_report_key(tt->input, key, 1);
		input_sync(tt->input);
		input_report_key(tt->input, key, 0);
		input_sync(tt->input);
	}
	return IRQ_HANDLED;
}

/* /sys/.../step_mm: finger travel per scroll step, tunable from settings. */
static ssize_t step_mm_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct aurora_tt *tt = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%d\n", tt->gs.cfg.step_um / 1000);
}

static ssize_t step_mm_store(struct device *dev, struct device_attribute *attr, const char *buf, size_t count)
{
	struct aurora_tt *tt = dev_get_drvdata(dev);
	unsigned int mm;

	if (kstrtouint(buf, 10, &mm) || mm < 3 || mm > 30)
		return -EINVAL;
	mutex_lock(&tt->lock);
	tt->gs.cfg.step_um = mm * 1000;
	mutex_unlock(&tt->lock);
	return count;
}
static DEVICE_ATTR_RW(step_mm);

static struct attribute *aurora_tt_attrs[] = { &dev_attr_step_mm.attr, NULL };
ATTRIBUTE_GROUPS(aurora_tt);

static int aurora_tt_probe(struct i2c_client *client)
{
	struct device *dev = &client->dev;
	struct aurora_tt *tt;
	int ret, i;

	tt = devm_kzalloc(dev, sizeof(*tt), GFP_KERNEL);
	if (!tt)
		return -ENOMEM;
	tt->client = client;
	mutex_init(&tt->lock);
	i2c_set_clientdata(client, tt);
	aurora_gesture_init(&tt->gs, NULL);

	if (device_property_read_u32(dev, "aurora,pad-length-um", &tt->pad_length_um))
		tt->pad_length_um = 40000;

	tt->reset = devm_gpiod_get_optional(dev, "reset", GPIOD_OUT_HIGH);
	if (IS_ERR(tt->reset))
		return dev_err_probe(dev, PTR_ERR(tt->reset), "reset gpio\n");
	if (tt->reset) {
		usleep_range(1000, 2000);
		gpiod_set_value_cansleep(tt->reset, 0);
		msleep(20);
	}

	ret = i2c_smbus_write_byte_data(client, AURORA_TT_REG_CTRL, 0x01);
	if (ret < 0)
		return dev_err_probe(dev, ret, "controller not responding\n");

	tt->input = devm_input_allocate_device(dev);
	if (!tt->input)
		return -ENOMEM;
	tt->input->name = "aurora-temple-touch";
	tt->input->id.bustype = BUS_I2C;
	for (i = 0; i < ARRAY_SIZE(aurora_tt_keys); i++)
		input_set_capability(tt->input, EV_KEY, aurora_tt_keys[i]);

	ret = input_register_device(tt->input);
	if (ret)
		return ret;

	return devm_request_threaded_irq(dev, client->irq, NULL, aurora_tt_irq,
					 IRQF_ONESHOT, "aurora-temple-touch", tt);
}

static const struct of_device_id aurora_tt_of_match[] = {
	{ .compatible = "aurora,temple-touch" },
	{ }
};
MODULE_DEVICE_TABLE(of, aurora_tt_of_match);

static const struct i2c_device_id aurora_tt_id[] = { { "aurora-temple-touch" }, { } };
MODULE_DEVICE_TABLE(i2c, aurora_tt_id);

static struct i2c_driver aurora_tt_driver = {
	.driver = {
		.name = "aurora-temple-touch",
		.of_match_table = aurora_tt_of_match,
		.dev_groups = aurora_tt_groups,
	},
#if LINUX_VERSION_CODE < KERNEL_VERSION(6, 3, 0)
	.probe_new = aurora_tt_probe,	/* GKI 5.15 / 6.1 kernels in the QCS8550 BSPs */
#else
	.probe = aurora_tt_probe,
#endif
	.id_table = aurora_tt_id,
};
module_i2c_driver(aurora_tt_driver);

MODULE_DESCRIPTION("Aurora glasses temple touchpad");
MODULE_LICENSE("GPL");
