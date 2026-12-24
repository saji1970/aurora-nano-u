// SPDX-License-Identifier: GPL-2.0
/*
 * Aurora G1 display controller, as a Linux frame buffer (/dev/fb0): RGB565,
 * two buffers for tear-free updates (FBIOPAN_DISPLAY), FBIO_WAITFORVSYNC.
 * A DRM/KMS driver replaces this once the chip has a GPU.
 */
#include <linux/dma-mapping.h>
#include <linux/fb.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/of_reserved_mem.h>
#include <linux/platform_device.h>
#include <linux/wait.h>

#define DSP_CTRL	0x00
#define  CTRL_ENABLE	BIT(0)
#define  CTRL_VBL_IRQ	BIT(2)
#define DSP_STATUS	0x04
#define  STATUS_VBLANK	BIT(0)
#define  STATUS_UNDERFLOW BIT(1)
#define DSP_FBADDR	0x08
#define DSP_STRIDE	0x0C
#define DSP_HTIM0	0x10
#define DSP_HTIM1	0x14
#define DSP_VTIM0	0x18
#define DSP_VTIM1	0x1C
#define DSP_PIXDIV	0x20
#define DSP_ID		0x28
#define  DSP_ID_VALUE	0x44535031

struct aurora_fb {
	void __iomem *regs;
	dma_addr_t dma;
	size_t size;
	wait_queue_head_t vbl_wait;
	unsigned int vbl_count;
	u32 palette[16];
};

static irqreturn_t aurora_fb_irq(int irq, void *data)
{
	struct aurora_fb *fb = data;
	u32 st = readl(fb->regs + DSP_STATUS);

	if (!(st & STATUS_VBLANK))
		return IRQ_NONE;
	writel(st, fb->regs + DSP_STATUS);
	fb->vbl_count++;
	wake_up_interruptible(&fb->vbl_wait);
	return IRQ_HANDLED;
}

static int aurora_fb_setcolreg(unsigned int regno, unsigned int r, unsigned int g,
			       unsigned int b, unsigned int transp, struct fb_info *info)
{
	struct aurora_fb *fb = info->par;

	if (regno >= 16)
		return -EINVAL;
	fb->palette[regno] = (r & 0xF800) | (g & 0xFC00) >> 5 | b >> 11;
	return 0;
}

static int aurora_fb_pan(struct fb_var_screeninfo *var, struct fb_info *info)
{
	struct aurora_fb *fb = info->par;

	/* taken over by the hardware at the start of the next frame */
	writel(fb->dma + var->yoffset * info->fix.line_length, fb->regs + DSP_FBADDR);
	return 0;
}

static int aurora_fb_wait_vsync(struct aurora_fb *fb)
{
	unsigned int now = READ_ONCE(fb->vbl_count);
	long left;

	/* the interrupt only runs while somebody waits */
	writel(STATUS_VBLANK, fb->regs + DSP_STATUS);
	writel(CTRL_ENABLE | CTRL_VBL_IRQ, fb->regs + DSP_CTRL);
	left = wait_event_interruptible_timeout(fb->vbl_wait,
						READ_ONCE(fb->vbl_count) != now, HZ);
	writel(CTRL_ENABLE, fb->regs + DSP_CTRL);
	return left < 0 ? left : left ? 0 : -ETIMEDOUT;
}

static int aurora_fb_ioctl(struct fb_info *info, unsigned int cmd, unsigned long arg)
{
	return cmd == FBIO_WAITFORVSYNC ? aurora_fb_wait_vsync(info->par) : -ENOTTY;
}

static int aurora_fb_mmap(struct fb_info *info, struct vm_area_struct *vma)
{
	struct aurora_fb *fb = info->par;

	return dma_mmap_coherent(info->device, vma, info->screen_buffer, fb->dma, fb->size);
}

static const struct fb_ops aurora_fb_ops = {
	.owner		= THIS_MODULE,
	__FB_DEFAULT_DMAMEM_OPS_RDWR,
	__FB_DEFAULT_DMAMEM_OPS_DRAW,
	.fb_setcolreg	= aurora_fb_setcolreg,
	.fb_pan_display	= aurora_fb_pan,
	.fb_ioctl	= aurora_fb_ioctl,
	.fb_mmap	= aurora_fb_mmap,
};

static int aurora_fb_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct fb_info *info;
	struct aurora_fb *fb;
	u32 t[9];		/* hactive hfp hsync hbp vactive vfp vsync vbp clocks-per-pixel */
	int irq, ret;

	ret = of_property_read_u32_array(dev->of_node, "aurora,timing", t, ARRAY_SIZE(t));
	if (ret)
		return dev_err_probe(dev, ret, "aurora,timing missing\n");

	info = devm_kzalloc(dev, sizeof(*info) + sizeof(*fb), GFP_KERNEL);
	if (!info)
		return -ENOMEM;
	fb = (struct aurora_fb *)(info + 1);
	info->par = fb;
	info->device = dev;
	init_waitqueue_head(&fb->vbl_wait);

	fb->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(fb->regs))
		return PTR_ERR(fb->regs);
	if (readl(fb->regs + DSP_ID) != DSP_ID_VALUE)
		return dev_err_probe(dev, -ENODEV, "no Aurora display controller here\n");

	ret = of_reserved_mem_device_init(dev);
	if (ret)
		return dev_err_probe(dev, ret, "no memory-region\n");
	info->fix.line_length = ALIGN(t[0] * 2, 8);
	fb->size = PAGE_ALIGN(info->fix.line_length * t[4] * 2);
	info->screen_buffer = dmam_alloc_coherent(dev, fb->size, &fb->dma, GFP_KERNEL);
	if (!info->screen_buffer)
		return -ENOMEM;

	strscpy(info->fix.id, "aurora", sizeof(info->fix.id));
	info->fix.type = FB_TYPE_PACKED_PIXELS;
	info->fix.visual = FB_VISUAL_TRUECOLOR;
	info->fix.smem_start = fb->dma;
	info->fix.smem_len = fb->size;
	info->fix.ypanstep = 1;
	info->var.xres = info->var.xres_virtual = t[0];
	info->var.yres = t[4];
	info->var.yres_virtual = t[4] * 2;
	info->var.bits_per_pixel = 16;
	info->var.red   = (struct fb_bitfield){ .offset = 11, .length = 5 };
	info->var.green = (struct fb_bitfield){ .offset = 5,  .length = 6 };
	info->var.blue  = (struct fb_bitfield){ .offset = 0,  .length = 5 };
	info->var.activate = FB_ACTIVATE_NOW;
	info->flags = FBINFO_VIRTFB | FBINFO_HWACCEL_YPAN;
	info->screen_size = fb->size;
	info->fbops = &aurora_fb_ops;
	info->pseudo_palette = fb->palette;

	irq = platform_get_irq(pdev, 0);
	if (irq < 0)
		return irq;
	ret = devm_request_irq(dev, irq, aurora_fb_irq, 0, "aurora-fb", fb);
	if (ret)
		return ret;

	/* keep the start-up picture of the boot ROM until the OS draws */
	if ((readl(fb->regs + DSP_CTRL) & CTRL_ENABLE) &&
	    readl(fb->regs + DSP_STRIDE) == info->fix.line_length &&
	    readl(fb->regs + DSP_VTIM0) == (t[5] << 16 | t[4])) {
		size_t n = info->fix.line_length * t[4];
		void __iomem *old = ioremap_wc(readl(fb->regs + DSP_FBADDR), n);

		if (old) {
			memcpy_fromio(info->screen_buffer, old, n);
			iounmap(old);
		}
	}

	writel(fb->dma, fb->regs + DSP_FBADDR);
	writel(info->fix.line_length, fb->regs + DSP_STRIDE);
	writel(t[1] << 16 | t[0], fb->regs + DSP_HTIM0);
	writel(t[3] << 16 | t[2], fb->regs + DSP_HTIM1);
	writel(t[5] << 16 | t[4], fb->regs + DSP_VTIM0);
	writel(t[7] << 16 | t[6], fb->regs + DSP_VTIM1);
	writel(t[8] - 1, fb->regs + DSP_PIXDIV);
	writel(STATUS_VBLANK | STATUS_UNDERFLOW, fb->regs + DSP_STATUS);
	writel(CTRL_ENABLE, fb->regs + DSP_CTRL);

	ret = register_framebuffer(info);
	if (ret) {
		writel(0, fb->regs + DSP_CTRL);
		return ret;
	}
	dev_info(dev, "fb%d: %ux%u RGB565\n", info->node, t[0], t[4]);
	return 0;
}

static const struct of_device_id aurora_fb_of_match[] = {
	{ .compatible = "aurora,g1-display" },
	{ }
};

static struct platform_driver aurora_fb_driver = {
	.probe	= aurora_fb_probe,
	.driver	= {
		.name			= "aurora-fb",
		.of_match_table		= aurora_fb_of_match,
		.suppress_bind_attrs	= true,
	},
};
builtin_platform_driver(aurora_fb_driver);
