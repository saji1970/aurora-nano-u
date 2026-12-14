// SPDX-License-Identifier: GPL-2.0
/*
 * Aurora glasses temple touchpad: Azoteq IQS7211E on the right-temple flex
 * (hardware/temple-touchpad), read over I2C with its RDY line as interrupt.
 *
 * Two modes, switched at run time through sysfs (`mode`):
 *
 *   mouse (default)  relative pointer: cursor, tap to click, tap-and-drag,
 *                    two-finger tap = right click (Android: Back), two-finger
 *                    slide = scroll wheel, long press = assistant key.
 *                    Android shows a mouse cursor for it.
 *   dpad             swipe/tap navigation keys (aurora-temple-touch.kl):
 *                    Android moves focus like a TV remote.
 *
 * The chip is set up by the driver at probe: the sensor's Rx/Tx pin map and
 * cycle allocation (aurora_iqs7211e.h), resolution, event mode. Gestures are
 * recognised in software (aurora_touch_pointer.c, aurora_touch_gesture.c),
 * which the host unit tests in os/kernel/test cover.
 *
 * Communication: the IQS7211E only talks inside a "window", signalled by
 * RDY low. Outside one it stretches the clock until the next window (Comms
 * Request disabled, its default), so a transfer is always safe; the driver
 * also waits for RDY first where it can. A STOP closes the window.
 *
 * RDY doubles as the chip's MCLR reset input. Describe it as
 *   rdy-gpios = <&tlmm N (GPIO_ACTIVE_LOW | GPIO_OPEN_DRAIN)>;
 * and the driver resets the chip by holding it low.
 *
 * The mainline driver drivers/input/touchscreen/iqs7211.c (Linux 6.6+) also
 * supports this chip as a multi-touch device; this driver exists for the
 * 5.15/6.1 GKI kernels in the QCS8550 BSPs and for the mouse/dpad modes.
 */
#include <linux/i2c.h>
#include <linux/input.h>
#include <linux/interrupt.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/gpio/consumer.h>
#include <linux/delay.h>
#include <linux/jiffies.h>
#include <linux/mutex.h>
#include <linux/property.h>
#include <linux/version.h>
#if LINUX_VERSION_CODE >= KERNEL_VERSION(6, 12, 0)
#include <linux/unaligned.h>
#else
#include <asm/unaligned.h>
#endif
#include "aurora_iqs7211e.h"
#include "aurora_touch_gesture.h"
#include "aurora_touch_pointer.h"

#define AURORA_TT_RETRIES	5

enum aurora_tt_mode { AURORA_TT_MOUSE, AURORA_TT_DPAD };

struct aurora_tt {
	struct i2c_client *client;
	struct input_dev *input;
	struct gpio_desc *rdy;
	struct aurora_gesture_state gs;
	struct aurora_pointer_state ps;
	struct mutex lock;
	enum aurora_tt_mode mode;
	bool swap_xy, invert_x, invert_y;
	u32 pad_length_um;
	unsigned int speed;		/* 1..20, 5 = 1 pixel per count */
};

static const unsigned int aurora_tt_keys[] = {
	KEY_RIGHT, KEY_LEFT, KEY_ENTER, KEY_BACK, KEY_ASSISTANT, BTN_LEFT, BTN_RIGHT,
};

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

/* ---- I2C ---------------------------------------------------------------- */

static void aurora_tt_wait_rdy(struct aurora_tt *tt, unsigned int timeout_ms)
{
	unsigned long end = jiffies + msecs_to_jiffies(timeout_ms);

	if (!tt->rdy)
		return;
	/* Active-low line described as GPIO_ACTIVE_LOW: 1 means "window open". */
	while (gpiod_get_value_cansleep(tt->rdy) <= 0 && time_before(jiffies, end))
		usleep_range(200, 400);
}

static int aurora_tt_read(struct aurora_tt *tt, u8 reg, void *buf, u16 len)
{
	struct i2c_msg msg[2] = {
		{ .addr = tt->client->addr, .flags = 0, .len = 1, .buf = &reg },
		{ .addr = tt->client->addr, .flags = I2C_M_RD, .len = len, .buf = buf },
	};
	int i, ret = -EIO;

	for (i = 0; i < AURORA_TT_RETRIES; i++) {
		ret = i2c_transfer(tt->client->adapter, msg, 2);
		if (ret == 2 && get_unaligned_le16(buf) != IQS7211E_COMMS_ERROR)
			return 0;
		ret = ret < 0 ? ret : -EAGAIN;
		aurora_tt_wait_rdy(tt, 50);
	}
	return ret;
}

static int aurora_tt_read_word(struct aurora_tt *tt, u8 reg, u16 *val)
{
	__le16 w;
	int ret = aurora_tt_read(tt, reg, &w, sizeof(w));

	if (!ret)
		*val = le16_to_cpu(w);
	return ret;
}

static int aurora_tt_write(struct aurora_tt *tt, u8 reg, const void *data, u16 len)
{
	u8 buf[1 + 34];
	int i, ret = -EIO;

	if (len > sizeof(buf) - 1)
		return -EINVAL;
	buf[0] = reg;
	memcpy(buf + 1, data, len);
	for (i = 0; i < AURORA_TT_RETRIES; i++) {
		aurora_tt_wait_rdy(tt, 50);
		ret = i2c_master_send(tt->client, buf, len + 1);
		if (ret == len + 1)
			return 0;
		ret = ret < 0 ? ret : -EIO;
	}
	return ret;
}

static int aurora_tt_write_words(struct aurora_tt *tt, u8 reg, const u16 *val, int n)
{
	__le16 w[8];
	int i;

	for (i = 0; i < n; i++)
		w[i] = cpu_to_le16(val[i]);
	return aurora_tt_write(tt, reg, w, n * sizeof(w[0]));
}

/* ---- chip set-up -------------------------------------------------------- */

static void aurora_tt_hard_reset(struct aurora_tt *tt)
{
	if (!tt->rdy)
		return;
	/* Hold RDY/MCLR low long enough to land between the chip's own pulses. */
	gpiod_direction_output(tt->rdy, 1);
	msleep(150);
	gpiod_direction_input(tt->rdy);
	usleep_range(2500, 3000);
	aurora_tt_wait_rdy(tt, 1000);
}

static int aurora_tt_init_chip(struct aurora_tt *tt)
{
	static const u8 rx[] = AURORA_TP_RX_MAP, tx[] = AURORA_TP_TX_MAP;
	struct device *dev = &tt->client->dev;
	u8 map[IQS7211E_NUM_PINS], cycles[IQS7211E_NUM_CYCLES][3];
	u16 prod, cfg, tp_rx, w[4];
	int ret;

	if (iqs7211e_build_cycles(rx, AURORA_TP_NUM_RX, tx, AURORA_TP_NUM_TX, map, cycles) < 0)
		return -EINVAL;

	ret = aurora_tt_read_word(tt, IQS7211E_REG_PROD_NUM, &prod);
	if (ret)
		return dev_err_probe(dev, ret, "no reply from the touchpad controller\n");
	if (prod != IQS7211E_PROD_NUM)
		return dev_err_probe(dev, -ENODEV, "product number %u, expected IQS7211E (%u)\n",
				     prod, IQS7211E_PROD_NUM);

	ret = aurora_tt_read_word(tt, IQS7211E_REG_CONFIG, &cfg);
	if (ret)
		return ret;
	/* Plain STOP ends a window, no forced comms, events off while configuring. */
	cfg &= ~(IQS7211E_CONFIG_COMMS_REQ | IQS7211E_CONFIG_COMMS_END | IQS7211E_CONFIG_EVENT_MASK);
	w[0] = IQS7211E_SYS_CTRL_ACK_RESET;
	w[1] = cfg;
	ret = aurora_tt_write_words(tt, IQS7211E_REG_SYS_CTRL, w, 2);
	if (ret)
		return ret;

	ret = aurora_tt_read_word(tt, IQS7211E_REG_TP_RX, &tp_rx);
	if (ret)
		return ret;
	w[0] = (AURORA_TP_NUM_RX << 8) | (tp_rx & 0xff);
	w[1] = (2 << 8) | AURORA_TP_NUM_TX;          /* two fingers */
	w[2] = AURORA_TP_X_RES;
	w[3] = AURORA_TP_Y_RES;
	ret = aurora_tt_write_words(tt, IQS7211E_REG_TP_RX, w, 4);
	if (ret)
		return ret;

	ret = aurora_tt_write(tt, IQS7211E_REG_RXTX_MAP, map, sizeof(map));
	if (!ret)
		ret = aurora_tt_write(tt, IQS7211E_REG_CYCLES_A, cycles[0], IQS7211E_CYCLES_A * 3);
	if (!ret)
		ret = aurora_tt_write(tt, IQS7211E_REG_CYCLES_B, cycles[IQS7211E_CYCLES_A],
				      IQS7211E_CYCLES_B * 3);
	if (ret)
		return ret;

	w[0] = 0;                                    /* on-chip gestures off: done in software */
	ret = aurora_tt_write_words(tt, IQS7211E_REG_GESTURE_EN, w, 1);
	if (ret)
		return ret;

	/* Re-calibrate for this sensor, then report only when something happens. */
	w[0] = IQS7211E_SYS_CTRL_TP_ATI;
	w[1] = cfg | IQS7211E_CONFIG_EVENT_MODE | IQS7211E_CONFIG_TP_EVENT | IQS7211E_CONFIG_ATI_EVENT;
	return aurora_tt_write_words(tt, IQS7211E_REG_SYS_CTRL, w, 2);
}

/* ---- reports ------------------------------------------------------------ */

static void aurora_tt_orient(struct aurora_tt *tt, s32 *x, s32 *y, s32 *rx, s32 *ry)
{
	if (tt->swap_xy) {
		swap(*x, *y);
		swap(*rx, *ry);
	}
	if (tt->invert_x) {
		*x = (tt->swap_xy ? AURORA_TP_Y_RES : AURORA_TP_X_RES) - *x;
		*rx = -*rx;
	}
	if (tt->invert_y) {
		*y = (tt->swap_xy ? AURORA_TP_X_RES : AURORA_TP_Y_RES) - *y;
		*ry = -*ry;
	}
}

static void aurora_tt_key(struct input_dev *in, unsigned int key)
{
	input_report_key(in, key, 1);
	input_sync(in);
	input_report_key(in, key, 0);
	input_sync(in);
}

static irqreturn_t aurora_tt_irq(int irq, void *data)
{
	struct aurora_tt *tt = data;
	struct input_dev *in = tt->input;
	__le16 r[IQS7211E_REPORT_WORDS];
	u16 info, s1, s2;
	s32 x, y, rx, ry;
	int fingers, i;
	u32 now = jiffies_to_msecs(jiffies);

	if (aurora_tt_read(tt, IQS7211E_REPORT_FIRST, r, sizeof(r)))
		return IRQ_HANDLED;

	info = le16_to_cpu(r[IQS7211E_REG_INFO - IQS7211E_REPORT_FIRST]);
	if (info & IQS7211E_INFO_SHOW_RESET) {
		dev_warn(&tt->client->dev, "controller reset, setting it up again\n");
		aurora_tt_init_chip(tt);
		return IRQ_HANDLED;
	}
	if (info & IQS7211E_INFO_TP_ATI_ERROR)
		dev_warn_ratelimited(&tt->client->dev, "trackpad calibration (ATI) error\n");

	s1 = le16_to_cpu(r[IQS7211E_REG_F1_X + 2 - IQS7211E_REPORT_FIRST]);
	s2 = le16_to_cpu(r[IQS7211E_REG_F2_X + 2 - IQS7211E_REPORT_FIRST]);
	fingers = (s1 != 0) + (s2 != 0);
	x = le16_to_cpu(r[IQS7211E_REG_F1_X - IQS7211E_REPORT_FIRST]);
	y = le16_to_cpu(r[IQS7211E_REG_F1_X + 1 - IQS7211E_REPORT_FIRST]);
	if (x == IQS7211E_NO_TOUCH)
		x = y = 0;
	rx = (s16)le16_to_cpu(r[0]);
	ry = (s16)le16_to_cpu(r[1]);
	aurora_tt_orient(tt, &x, &y, &rx, &ry);

	mutex_lock(&tt->lock);
	if (tt->mode == AURORA_TT_MOUSE) {
		struct aurora_pointer_out o;

		aurora_pointer_feed(&tt->ps, now, fingers, x, y, rx, ry, &o);
		mutex_unlock(&tt->lock);
		if (o.dx)
			input_report_rel(in, REL_X, o.dx);
		if (o.dy)
			input_report_rel(in, REL_Y, o.dy);
		if (o.wheel)
			input_report_rel(in, REL_WHEEL, o.wheel);
		if (o.hwheel)
			input_report_rel(in, REL_HWHEEL, o.hwheel);
		if (o.left == 1 || o.left == -1)
			input_report_key(in, BTN_LEFT, o.left == 1);
		input_sync(in);
		if (o.left == 2)
			aurora_tt_key(in, BTN_LEFT);
		if (o.right_click)
			aurora_tt_key(in, BTN_RIGHT);
		if (o.assist)
			aurora_tt_key(in, KEY_ASSISTANT);
	} else {
		enum aurora_gesture out[4];
		s32 x_um = (s32)(((s64)x * tt->pad_length_um) / AURORA_TP_X_RES);
		int n = aurora_gesture_feed(&tt->gs, now, fingers, x_um, out);

		mutex_unlock(&tt->lock);
		for (i = 0; i < n; i++)
			if (gesture_key(out[i]))
				aurora_tt_key(in, gesture_key(out[i]));
	}
	return IRQ_HANDLED;
}

/* ---- sysfs -------------------------------------------------------------- */

/* mode: "mouse" or "dpad" */
static ssize_t mode_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct aurora_tt *tt = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%s\n", tt->mode == AURORA_TT_MOUSE ? "mouse" : "dpad");
}

static ssize_t mode_store(struct device *dev, struct device_attribute *attr, const char *buf, size_t count)
{
	struct aurora_tt *tt = dev_get_drvdata(dev);
	enum aurora_tt_mode m;

	if (sysfs_streq(buf, "mouse"))
		m = AURORA_TT_MOUSE;
	else if (sysfs_streq(buf, "dpad"))
		m = AURORA_TT_DPAD;
	else
		return -EINVAL;
	mutex_lock(&tt->lock);
	if (tt->mode != m) {
		struct aurora_pointer_cfg pc = tt->ps.cfg;
		struct aurora_gesture_cfg gc = tt->gs.cfg;

		tt->mode = m;
		aurora_pointer_init(&tt->ps, &pc);	/* forget any touch in progress */
		aurora_gesture_init(&tt->gs, &gc);
	}
	mutex_unlock(&tt->lock);
	return count;
}
static DEVICE_ATTR_RW(mode);

/* speed: cursor speed 1..20; 5 = one pixel per count (40 px per mm) */
static ssize_t speed_show(struct device *dev, struct device_attribute *attr, char *buf)
{
	struct aurora_tt *tt = dev_get_drvdata(dev);

	return sysfs_emit(buf, "%u\n", tt->speed);
}

static ssize_t speed_store(struct device *dev, struct device_attribute *attr, const char *buf, size_t count)
{
	struct aurora_tt *tt = dev_get_drvdata(dev);
	unsigned int v;

	if (kstrtouint(buf, 10, &v) || v < 1 || v > 20)
		return -EINVAL;
	mutex_lock(&tt->lock);
	tt->speed = v;
	tt->ps.cfg.gain_256 = v * 256 / 5;
	mutex_unlock(&tt->lock);
	return count;
}
static DEVICE_ATTR_RW(speed);

/* step_mm: finger travel per scroll step in dpad mode */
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

static struct attribute *aurora_tt_attrs[] = {
	&dev_attr_mode.attr, &dev_attr_speed.attr, &dev_attr_step_mm.attr, NULL
};
ATTRIBUTE_GROUPS(aurora_tt);

/* ---- probe -------------------------------------------------------------- */

static int aurora_tt_probe(struct i2c_client *client)
{
	struct device *dev = &client->dev;
	struct aurora_tt *tt;
	int ret, i, irq;

	tt = devm_kzalloc(dev, sizeof(*tt), GFP_KERNEL);
	if (!tt)
		return -ENOMEM;
	tt->client = client;
	mutex_init(&tt->lock);
	i2c_set_clientdata(client, tt);
	aurora_gesture_init(&tt->gs, NULL);
	aurora_pointer_init(&tt->ps, NULL);
	tt->speed = 5;
	tt->mode = device_property_read_bool(dev, "aurora,dpad-mode") ? AURORA_TT_DPAD : AURORA_TT_MOUSE;
	tt->swap_xy = device_property_read_bool(dev, "aurora,swap-xy");
	tt->invert_x = device_property_read_bool(dev, "aurora,invert-x");
	tt->invert_y = device_property_read_bool(dev, "aurora,invert-y");
	if (device_property_read_u32(dev, "aurora,pad-length-um", &tt->pad_length_um))
		tt->pad_length_um = AURORA_TP_LENGTH_UM;

	tt->rdy = devm_gpiod_get_optional(dev, "rdy", GPIOD_IN);
	if (IS_ERR(tt->rdy))
		return dev_err_probe(dev, PTR_ERR(tt->rdy), "rdy gpio\n");
	aurora_tt_hard_reset(tt);

	ret = aurora_tt_init_chip(tt);
	if (ret)
		return ret;

	tt->input = devm_input_allocate_device(dev);
	if (!tt->input)
		return -ENOMEM;
	tt->input->name = "aurora-temple-touch";
	tt->input->id.bustype = BUS_I2C;
	for (i = 0; i < ARRAY_SIZE(aurora_tt_keys); i++)
		input_set_capability(tt->input, EV_KEY, aurora_tt_keys[i]);
	input_set_capability(tt->input, EV_REL, REL_X);
	input_set_capability(tt->input, EV_REL, REL_Y);
	input_set_capability(tt->input, EV_REL, REL_WHEEL);
	input_set_capability(tt->input, EV_REL, REL_HWHEEL);

	ret = input_register_device(tt->input);
	if (ret)
		return ret;

	irq = client->irq;
	if (irq <= 0 && tt->rdy)
		irq = gpiod_to_irq(tt->rdy);
	if (irq <= 0)
		return dev_err_probe(dev, -EINVAL, "no interrupt: give rdy-gpios or interrupts\n");
	return devm_request_threaded_irq(dev, irq, NULL, aurora_tt_irq,
					 IRQF_ONESHOT | IRQF_TRIGGER_FALLING, "aurora-temple-touch", tt);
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

MODULE_DESCRIPTION("Aurora glasses temple touchpad (Azoteq IQS7211E)");
MODULE_LICENSE("GPL");
