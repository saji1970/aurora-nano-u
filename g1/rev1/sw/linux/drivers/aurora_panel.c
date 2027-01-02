// SPDX-License-Identifier: GPL-2.0
/*
 * Aurora G1 serial display port, as a Linux frame buffer (/dev/fb0): RGB565 with two
 * buffers. The display keeps the picture itself, so a buffer is sent when software
 * shows it (FBIOPAN_DISPLAY); FBIO_WAITFORVSYNC waits until it has been sent. Drawing
 * into the buffer that is on show changes nothing until then.
 *
 * What is particular to a display is in struct panel_type. Another display that keeps
 * its picture is another entry there, chosen by the device tree (aurora,display).
 */
#include <linux/delay.h>
#include <linux/dma-mapping.h>
#include <linux/fb.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/iopoll.h>
#include <linux/ktime.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/of_reserved_mem.h>
#include <linux/platform_device.h>
#include <linux/unaligned.h>
#include <linux/wait.h>

#define PNL_CTRL	0x00
#define  CTRL_START	BIT(0)
#define  CTRL_IRQ	BIT(1)
#define  CTRL_QUAD	BIT(2)
#define  CTRL_BRIGHTEST	BIT(3)		/* coloured text stays readable in one colour */
#define  CTRL_GREY4	(0 << 4)
#define  CTRL_GREY8	(1 << 4)
#define  CTRL_RGB565	(2 << 4)
#define  CTRL_RGB888	(3 << 4)
#define  CTRL_DIV(n)	((n) << 8)
#define PNL_STATUS	0x04
#define  STATUS_BUSY	BIT(0)
#define  STATUS_DONE	BIT(1)
#define PNL_ADDR	0x08
#define PNL_STRIDE	0x0C
#define PNL_SIZE	0x10
#define PNL_BUS		0x14
#define  BUS_MODE(n)	(n)
#define  BUS_DIR		BIT(3)		/* D4 tells a level shifter which way D1 points */
#define  BUS_LINES(n)	((n) << 8)
#define  BUS_GAP(n)	((n) << 16)
#define  BUS_LEAD(n)	((n) << 24)
#define PNL_HEAD0	0x18
#define PNL_BYTE	0x1C
#define  BYTE_KEEP	BIT(8)
#define PNL_FRAMES	0x20
#define PNL_ID		0x24
#define  PNL_ID_VALUE	0x504E4C32
#define PNL_HEAD1	0x28
#define PNL_HCTL	0x2C
#define PNL_AFTER	0x30
#define PNL_ACTL	0x34
#define  ACTL_CLOSING(n) ((n) << 8)

struct panel_type {
	const char *name, *title;
	unsigned int xres, yres;
	u16 id;				/* answer to id_cmd */
	u8 id_cmd;
	u32 bus;			/* SPI mode and pauses */
	u32 ctrl1, ctrl4;		/* pixels on one line, on four */
	u8 head1[8], head4[8];		/* what goes before the pixels of a whole picture */
	u32 hctl;			/* how many bytes that is */
	u32 after, actl1, actl4;	/* the command after them, closing bytes */
	unsigned int rest_us;		/* pause the display needs after that command */
	const u8 *start;		/* start-up commands */
	unsigned int start_len;
};

/* opcode, number of values, values; opcode 0 = wait, ms; 0 ms = send a black
 * picture without showing it. The same as sw/panel.h */
static const u8 jbd013_start[] = {
	0x66, 0,  0, 1,  0x99, 0,  0, 10,	/* reset enable, reset */
	0x06, 0,  0x01, 1, 0x10,		/* write enable, status 1 */
	0x46, 1, 0x0F,  0x31, 1, 0x04,		/* LED current, status 2 */
	/* black at the four extreme positions, or the edge of the display may stay lit */
	0, 0,
	0xC0, 2, 0x00, 0x00,  0x97, 0,  0, 2,  0xC0, 2, 0x00, 0x14,  0x97, 0,  0, 2,
	0xC0, 2, 0x18, 0x00,  0x97, 0,  0, 2,  0xC0, 2, 0x18, 0x14,  0x97, 0,  0, 2,
	0xC0, 2, 0x0C, 0x0A,  0x97, 0,  0, 2,	/* picture offset: centred */
	0x71, 0,  0x73, 0,			/* normal display, mirrored for the prism */
	0xA3, 0,  0x97, 0,  0, 2,		/* display on */
};

static const struct panel_type panel_types[] = {
	{
		/* JBD 0.13" green micro-LED, 16 levels. Pixels: 02 or 62, row << 10 | column, an empty
		 * byte, at least 4 closing clocks; 97 shows the picture. */
		.name = "jbd013vga", .title = "micro-LED projector",
		.xres = 640, .yres = 480,
		.id = 0x4010, .id_cmd = 0x9F,
		.bus = BUS_MODE(3) | BUS_DIR | BUS_GAP(63) | BUS_LEAD(1),	/* 1.3 us between commands */
		.ctrl1 = CTRL_GREY4 | CTRL_BRIGHTEST | CTRL_DIV(0),
		.ctrl4 = CTRL_GREY4 | CTRL_BRIGHTEST | CTRL_DIV(0) | CTRL_QUAD,
		.head1 = { 0x02, 0, 0, 0, 0xFF }, .head4 = { 0x62, 0, 0, 0, 0xFF }, .hctl = 5,
		.after = 0x97, .actl1 = ACTL_CLOSING(1) | 1, .actl4 = ACTL_CLOSING(2) | 1,
		.rest_us = 1100,
		.start = jbd013_start, .start_len = sizeof(jbd013_start),
	},
};

struct aurora_panel {
	const struct panel_type *type;
	u32 lines;
	void __iomem *regs;
	dma_addr_t dma;
	size_t size;
	wait_queue_head_t idle;
	ktime_t sent;			/* when the last picture was complete */
	u32 palette[16];
};

static irqreturn_t aurora_panel_irq(int irq, void *data)
{
	struct aurora_panel *p = data;

	if (!(readl(p->regs + PNL_STATUS) & STATUS_DONE))
		return IRQ_NONE;
	writel(STATUS_DONE, p->regs + PNL_STATUS);
	p->sent = ktime_get();
	wake_up(&p->idle);
	return IRQ_HANDLED;
}

static bool panel_idle(struct aurora_panel *p)
{
	return !(readl(p->regs + PNL_STATUS) & STATUS_BUSY);
}

/* "done" comes a few clocks before the port is idle, so look again after a while */
static int panel_wait(struct aurora_panel *p)
{
	int i;

	for (i = 0; i < 100; i++)
		if (wait_event_timeout(p->idle, panel_idle(p), msecs_to_jiffies(10)))
			return 0;
	return -ETIMEDOUT;
}

static int panel_show(struct aurora_panel *p, u32 offset)
{
	int ret = panel_wait(p);
	s64 us;

	if (ret)
		return ret;
	/* the display is still taking over the picture before this one */
	us = p->type->rest_us - ktime_us_delta(ktime_get(), p->sent);
	if (us > 0)
		usleep_range(us, us + 200);
	writel(p->dma + offset, p->regs + PNL_ADDR);
	writel(CTRL_START | CTRL_IRQ | (p->lines == 4 ? p->type->ctrl4 : p->type->ctrl1), p->regs + PNL_CTRL);
	return 0;
}

/* everything about a picture that stays the same */
static void panel_format(struct aurora_panel *p)
{
	const struct panel_type *t = p->type;
	const u8 *head = p->lines == 4 ? t->head4 : t->head1;

	writel(t->xres * 2, p->regs + PNL_STRIDE);
	writel(t->yres << 16 | t->xres, p->regs + PNL_SIZE);
	writel(get_unaligned_le32(head), p->regs + PNL_HEAD0);
	writel(get_unaligned_le32(head + 4), p->regs + PNL_HEAD1);
	writel(t->hctl, p->regs + PNL_HCTL);
	writel(t->after, p->regs + PNL_AFTER);
	writel(p->lines == 4 ? t->actl4 : t->actl1, p->regs + PNL_ACTL);
}

static u8 panel_byte(struct aurora_panel *p, u8 b, bool more)
{
	u32 st;

	writel(b | (more ? BYTE_KEEP : 0), p->regs + PNL_BYTE);
	readl_poll_timeout(p->regs + PNL_STATUS, st, !(st & STATUS_BUSY), 0, 1000);
	return readl(p->regs + PNL_BYTE);
}

static u16 panel_identity(struct aurora_panel *p)
{
	u16 id;

	panel_byte(p, p->type->id_cmd, true);
	panel_byte(p, 0, true);		/* empty */
	id = panel_byte(p, 0, true) << 8;
	return id | panel_byte(p, 0, false);
}

/* the frame buffer is still all zero */
static void panel_black(struct aurora_panel *p)
{
	const struct panel_type *t = p->type;

	panel_format(p);
	writel(p->dma, p->regs + PNL_ADDR);
	writel((p->lines == 4 ? t->actl4 : t->actl1) & ~7, p->regs + PNL_ACTL);
	writel(CTRL_START | (p->lines == 4 ? t->ctrl4 : t->ctrl1), p->regs + PNL_CTRL);
	panel_wait(p);
	writel(CTRL_DIV(1), p->regs + PNL_CTRL);
}

static void panel_init(struct aurora_panel *p)
{
	const u8 *c = p->type->start;
	unsigned int i = 0;

	while (i < p->type->start_len) {
		u8 op = c[i++], n = c[i++];

		if (!op && !n) {
			panel_black(p);
			continue;
		}
		if (!op) {
			usleep_range(1000 * n, 1100 * n);
			continue;
		}
		panel_byte(p, op, n);
		while (n--)
			panel_byte(p, c[i++], n);
	}
}

static int aurora_panel_setcolreg(unsigned int regno, unsigned int r, unsigned int g,
				  unsigned int b, unsigned int transp, struct fb_info *info)
{
	struct aurora_panel *p = info->par;

	if (regno >= 16)
		return -EINVAL;
	p->palette[regno] = (r & 0xF800) | (g & 0xFC00) >> 5 | b >> 11;
	return 0;
}

static int aurora_panel_pan(struct fb_var_screeninfo *var, struct fb_info *info)
{
	return panel_show(info->par, var->yoffset * info->fix.line_length);
}

static int aurora_panel_ioctl(struct fb_info *info, unsigned int cmd, unsigned long arg)
{
	return cmd == FBIO_WAITFORVSYNC ? panel_wait(info->par) : -ENOTTY;
}

static int aurora_panel_mmap(struct fb_info *info, struct vm_area_struct *vma)
{
	struct aurora_panel *p = info->par;

	return dma_mmap_coherent(info->device, vma, info->screen_buffer, p->dma, p->size);
}

static const struct fb_ops aurora_panel_ops = {
	.owner		= THIS_MODULE,
	__FB_DEFAULT_DMAMEM_OPS_RDWR,
	__FB_DEFAULT_DMAMEM_OPS_DRAW,
	.fb_setcolreg	= aurora_panel_setcolreg,
	.fb_pan_display	= aurora_panel_pan,
	.fb_ioctl	= aurora_panel_ioctl,
	.fb_mmap	= aurora_panel_mmap,
};

static int aurora_panel_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct fb_info *info;
	const struct panel_type *t = &panel_types[0];
	struct aurora_panel *p;
	const char *name = NULL;
	u32 order = 0xE4;		/* D3 carries the high bit */
	unsigned int i;
	bool started;
	int irq, ret;
	u16 id;

	info = devm_kzalloc(dev, sizeof(*info) + sizeof(*p), GFP_KERNEL);
	if (!info)
		return -ENOMEM;
	p = (struct aurora_panel *)(info + 1);
	info->par = p;
	info->device = dev;
	init_waitqueue_head(&p->idle);

	of_property_read_string(dev->of_node, "aurora,display", &name);
	for (i = 0; name && strcmp(name, panel_types[i].name); )
		if (++i == ARRAY_SIZE(panel_types))
			return dev_err_probe(dev, -EINVAL, "unknown display %s\n", name);
	t = p->type = &panel_types[i];
	p->lines = 4;
	of_property_read_u32(dev->of_node, "aurora,lines", &p->lines);
	of_property_read_u32(dev->of_node, "aurora,line-order", &order);
	if ((p->lines != 1 && p->lines != 4) || order > 0xFF)
		return dev_err_probe(dev, -EINVAL, "display on 1 or 4 lines only\n");

	p->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(p->regs))
		return PTR_ERR(p->regs);
	if (readl(p->regs + PNL_ID) != PNL_ID_VALUE)
		return dev_err_probe(dev, -ENODEV, "no Aurora display port here\n");
	ret = panel_wait(p);		/* the boot ROM may still be sending */
	if (ret)
		return dev_err_probe(dev, ret, "display port is stuck\n");

	/* The boot ROM has started the display if it showed the start-up picture. */
	started = readl(p->regs + PNL_FRAMES);
	writel(CTRL_DIV(1), p->regs + PNL_CTRL);
	writel(t->bus | BUS_LINES(order), p->regs + PNL_BUS);
	id = panel_identity(p);
	if (id != t->id)
		return dev_err_probe(dev, -ENODEV, "display says %04x, not %04x\n", id, t->id);

	ret = of_reserved_mem_device_init(dev);
	if (ret)
		return dev_err_probe(dev, ret, "no memory-region\n");
	info->fix.line_length = t->xres * 2;
	p->size = PAGE_ALIGN(t->xres * 2 * t->yres * 2);
	info->screen_buffer = dmam_alloc_coherent(dev, p->size, &p->dma, GFP_KERNEL);
	if (!info->screen_buffer)
		return -ENOMEM;
	if (!started)
		panel_init(p);
	panel_format(p);

	strscpy(info->fix.id, "aurora", sizeof(info->fix.id));
	info->fix.type = FB_TYPE_PACKED_PIXELS;
	info->fix.visual = FB_VISUAL_TRUECOLOR;
	info->fix.smem_start = p->dma;
	info->fix.smem_len = p->size;
	info->fix.ypanstep = 1;
	info->var.xres = info->var.xres_virtual = t->xres;
	info->var.yres = t->yres;
	info->var.yres_virtual = t->yres * 2;
	info->var.bits_per_pixel = 16;
	info->var.red   = (struct fb_bitfield){ .offset = 11, .length = 5 };
	info->var.green = (struct fb_bitfield){ .offset = 5,  .length = 6 };
	info->var.blue  = (struct fb_bitfield){ .offset = 0,  .length = 5 };
	info->var.activate = FB_ACTIVATE_NOW;
	info->flags = FBINFO_VIRTFB | FBINFO_HWACCEL_YPAN;
	info->screen_size = p->size;
	info->fbops = &aurora_panel_ops;
	info->pseudo_palette = p->palette;

	writel(STATUS_DONE, p->regs + PNL_STATUS);
	irq = platform_get_irq(pdev, 0);
	if (irq < 0)
		return irq;
	ret = devm_request_irq(dev, irq, aurora_panel_irq, 0, "aurora-panel", p);
	if (ret)
		return ret;
	ret = register_framebuffer(info);
	if (ret)
		return ret;
	dev_info(dev, "fb%d: %ux%u %s%s\n", info->node, t->xres, t->yres, t->title,
		 started ? ", keeping the start-up picture" : "");
	return 0;
}

static const struct of_device_id aurora_panel_of_match[] = {
	{ .compatible = "aurora,g1-panel" },
	{ }
};

static struct platform_driver aurora_panel_driver = {
	.probe	= aurora_panel_probe,
	.driver	= {
		.name			= "aurora-panel",
		.of_match_table		= aurora_panel_of_match,
		.suppress_bind_attrs	= true,
	},
};
builtin_platform_driver(aurora_panel_driver);
