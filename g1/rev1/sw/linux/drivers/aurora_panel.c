// SPDX-License-Identifier: GPL-2.0
/*
 * Aurora G1 projector port, as a Linux frame buffer (/dev/fb0): RGB565 with two
 * buffers. The micro-LED projector keeps the picture itself, so a buffer is sent
 * when software shows it (FBIOPAN_DISPLAY); FBIO_WAITFORVSYNC waits until it has
 * been sent. Drawing into the buffer that is on show changes nothing until then.
 */
#include <linux/delay.h>
#include <linux/dma-mapping.h>
#include <linux/fb.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/iopoll.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/of_reserved_mem.h>
#include <linux/platform_device.h>
#include <linux/wait.h>

#define PNL_CTRL	0x00
#define  CTRL_START	BIT(0)
#define  CTRL_IRQ	BIT(1)
#define  CTRL_QUAD	BIT(2)
#define  CTRL_BRIGHTEST	BIT(3)		/* coloured text stays readable in one colour */
#define  CTRL_DIV(n)	((n) << 8)
#define PNL_STATUS	0x04
#define  STATUS_BUSY	BIT(0)
#define  STATUS_DONE	BIT(1)
#define PNL_ADDR	0x08
#define PNL_STRIDE	0x0C
#define PNL_SIZE	0x10
#define PNL_FIRST	0x14
#define PNL_OPCODE	0x18
#define PNL_BYTE	0x1C
#define  BYTE_KEEP	BIT(8)
#define PNL_FRAMES	0x20
#define PNL_ID		0x24
#define  PNL_ID_VALUE	0x504E4C31

#define PANEL_JBD4010	0x4010
#define XRES		640
#define YRES		480

struct aurora_panel {
	void __iomem *regs;
	dma_addr_t dma;
	size_t size;
	wait_queue_head_t idle;
	u32 palette[16];
};

static irqreturn_t aurora_panel_irq(int irq, void *data)
{
	struct aurora_panel *p = data;

	if (!(readl(p->regs + PNL_STATUS) & STATUS_DONE))
		return IRQ_NONE;
	writel(STATUS_DONE, p->regs + PNL_STATUS);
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

	if (ret)
		return ret;
	writel(p->dma + offset, p->regs + PNL_ADDR);
	writel(XRES * 2, p->regs + PNL_STRIDE);
	writel(YRES << 16 | XRES, p->regs + PNL_SIZE);
	writel(0, p->regs + PNL_FIRST);
	writel(0x9762, p->regs + PNL_OPCODE);
	writel(CTRL_START | CTRL_IRQ | CTRL_QUAD | CTRL_BRIGHTEST, p->regs + PNL_CTRL);
	return 0;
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

	panel_byte(p, 0x9F, true);
	panel_byte(p, 0, true);		/* empty */
	id = panel_byte(p, 0, true) << 8;
	return id | panel_byte(p, 0, false);
}

/* opcode, number of values, values; opcode 0 = wait, ms. The same as sw/panel.h */
static const u8 panel_start[] = {
	0x66, 0,  0, 1,  0x99, 0,  0, 10,	/* reset enable, reset */
	0x06, 0,  0x01, 1, 0x10,		/* write enable, status 1 */
	0xC0, 2, 0x0C, 0x0A,  0x97, 0,  0, 1,	/* picture offset: centred */
	0x71, 0,  0x73, 0,			/* normal display, mirrored for the prism */
	0x46, 1, 0x0F,  0x31, 1, 0x04,		/* LED current, status 2 */
	0xA3, 0,  0x97, 0,  0, 1,		/* display on */
};

static void panel_init(struct aurora_panel *p)
{
	unsigned int i = 0;

	while (i < sizeof(panel_start)) {
		u8 op = panel_start[i++], n = panel_start[i++];

		if (!op) {
			usleep_range(1000 * n, 1100 * n);
			continue;
		}
		panel_byte(p, op, n);
		while (n--)
			panel_byte(p, panel_start[i++], n);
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
	struct aurora_panel *p;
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

	p->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(p->regs))
		return PTR_ERR(p->regs);
	if (readl(p->regs + PNL_ID) != PNL_ID_VALUE)
		return dev_err_probe(dev, -ENODEV, "no Aurora projector port here\n");
	ret = panel_wait(p);		/* the boot ROM may still be sending */
	if (ret)
		return dev_err_probe(dev, ret, "projector port is stuck\n");

	/* The boot ROM has started the projector if it showed the start-up picture. */
	started = readl(p->regs + PNL_FRAMES);
	writel(CTRL_DIV(1), p->regs + PNL_CTRL);
	if (!started)
		panel_init(p);
	id = panel_identity(p);
	if (id != PANEL_JBD4010)
		return dev_err_probe(dev, -ENODEV, "projector says %04x, not %04x\n", id, PANEL_JBD4010);

	ret = of_reserved_mem_device_init(dev);
	if (ret)
		return dev_err_probe(dev, ret, "no memory-region\n");
	info->fix.line_length = XRES * 2;
	p->size = PAGE_ALIGN(XRES * 2 * YRES * 2);
	info->screen_buffer = dmam_alloc_coherent(dev, p->size, &p->dma, GFP_KERNEL);
	if (!info->screen_buffer)
		return -ENOMEM;

	strscpy(info->fix.id, "aurora", sizeof(info->fix.id));
	info->fix.type = FB_TYPE_PACKED_PIXELS;
	info->fix.visual = FB_VISUAL_TRUECOLOR;
	info->fix.smem_start = p->dma;
	info->fix.smem_len = p->size;
	info->fix.ypanstep = 1;
	info->var.xres = info->var.xres_virtual = XRES;
	info->var.yres = YRES;
	info->var.yres_virtual = YRES * 2;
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
	dev_info(dev, "fb%d: %ux%u micro-LED projector%s\n", info->node, XRES, YRES,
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
