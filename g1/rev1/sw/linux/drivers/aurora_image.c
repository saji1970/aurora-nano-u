// SPDX-License-Identifier: GPL-2.0
/*
 * Aurora G1 image block driver (/dev/aurora-image): one ioctl shrinks an RGB565
 * picture and returns it as RGB565 or as a complete JPEG file. The hardware makes
 * the compressed data; the header and the end mark are added here.
 *
 * Pictures are copied in and out. Once live video needs it, this should become a
 * V4L2 mem2mem encoder that takes the camera's buffers directly.
 */
#include <linux/completion.h>
#include <linux/dma-mapping.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/of_reserved_mem.h>
#include <linux/platform_device.h>
#include <linux/uaccess.h>
#include "aurora_uapi.h"
#include "jpeg.h"

#define IMG_CTRL	0x00
#define  CTRL_START	BIT(0)
#define  CTRL_IRQ	BIT(1)
#define  CTRL_JPEG	BIT(2)
#define IMG_STATUS	0x04
#define  STATUS_BUSY	BIT(0)
#define  STATUS_DONE	BIT(1)
#define  STATUS_LONG	BIT(2)
#define IMG_SRC		0x08
#define IMG_SSTRIDE	0x0C
#define IMG_SIZE	0x10
#define IMG_DST		0x14
#define IMG_DSTRIDE	0x18
#define IMG_LENGTH	0x1C
#define IMG_ID		0x20
#define  IMG_ID_VALUE	0x494D4731
#define IMG_QUANT	0x200

#define MAX_SIDE	4096

struct aurora_image {
	void __iomem *regs;
	struct device *dev;
	struct miscdevice misc;
	struct mutex lock;
	struct completion done;
};

static irqreturn_t aurora_image_irq(int irq, void *data)
{
	struct aurora_image *img = data;

	if (!(readl(img->regs + IMG_STATUS) & STATUS_DONE))
		return IRQ_NONE;
	writel(STATUS_DONE, img->regs + IMG_STATUS);
	complete(&img->done);
	return IRQ_HANDLED;
}

static int aurora_image_run(struct aurora_image *img, struct aurora_image_job *job)
{
	u8 __user *dst = u64_to_user_ptr(job->dst);
	size_t in = (size_t)job->width * job->height * 2, out;
	u32 w = job->width / job->shrink, h = job->height / job->shrink, len;
	dma_addr_t in_dma, out_dma;
	void *in_buf, *out_buf;
	u8 head[JPEG_HEADER];
	int i, ret = 0;

	if (job->quality) {
		if (job->dst_size < JPEG_HEADER + 2 + 8)
			return -ENOSPC;
		out = min_t(size_t, job->dst_size - JPEG_HEADER - 2, in + 4096);
		out = round_down(out, 8);
	} else {
		out = (size_t)w * h * 2;
		if (job->dst_size < out)
			return -ENOSPC;
	}
	in_buf = dma_alloc_coherent(img->dev, in, &in_dma, GFP_KERNEL);
	if (!in_buf)
		return -ENOMEM;
	out_buf = dma_alloc_coherent(img->dev, out, &out_dma, GFP_KERNEL);
	if (!out_buf) {
		ret = -ENOMEM;
		goto free_in;
	}
	if (copy_from_user(in_buf, u64_to_user_ptr(job->src), in)) {
		ret = -EFAULT;
		goto free_out;
	}

	if (readl(img->regs + IMG_STATUS) & STATUS_BUSY) {	/* a job that timed out */
		ret = -EIO;
		goto free_out;
	}
	reinit_completion(&img->done);
	if (job->quality)
		for (i = 0; i < 128; i++)
			writel(jpeg_recip(jpeg_step(i / 64, i % 64, job->quality)),
			       img->regs + IMG_QUANT + 4 * i);
	writel(in_dma, img->regs + IMG_SRC);
	writel(job->width * 2, img->regs + IMG_SSTRIDE);
	writel(job->height << 16 | job->width, img->regs + IMG_SIZE);
	writel(out_dma, img->regs + IMG_DST);
	writel(job->quality ? out : w * 2, img->regs + IMG_DSTRIDE);
	writel(CTRL_START | CTRL_IRQ | (job->quality ? CTRL_JPEG : 0) |
	       ilog2(job->shrink) << 4, img->regs + IMG_CTRL);
	if (!wait_for_completion_timeout(&img->done, 2 * HZ)) {
		/* the hardware may still write: these buffers are lost */
		dev_err(img->dev, "no answer\n");
		return -ETIMEDOUT;
	}

	if (!job->quality) {
		job->length = out;
		if (copy_to_user(dst, out_buf, out))
			ret = -EFAULT;
		goto free_out;
	}
	if (readl(img->regs + IMG_STATUS) & STATUS_LONG) {
		ret = -ENOSPC;
		goto free_out;
	}
	len = readl(img->regs + IMG_LENGTH);
	jpeg_header(head, w, h, job->quality);
	if (copy_to_user(dst, head, JPEG_HEADER) ||
	    copy_to_user(dst + JPEG_HEADER, out_buf, len) ||
	    copy_to_user(dst + JPEG_HEADER + len, "\xFF\xD9", 2))
		ret = -EFAULT;
	job->length = JPEG_HEADER + len + 2;
free_out:
	dma_free_coherent(img->dev, out, out_buf, out_dma);
free_in:
	dma_free_coherent(img->dev, in, in_buf, in_dma);
	return ret;
}

static long aurora_image_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	struct aurora_image *img = container_of(file->private_data, struct aurora_image, misc);
	struct aurora_image_job job;
	int ret;

	if (cmd != AURORA_IMAGE_RUN)
		return -ENOTTY;
	if (copy_from_user(&job, (void __user *)arg, sizeof(job)))
		return -EFAULT;
	if ((job.shrink != 1 && job.shrink != 2 && job.shrink != 4 && job.shrink != 8) ||
	    !job.width || job.width > MAX_SIDE || job.width % (16 * job.shrink) ||
	    !job.height || job.height > MAX_SIDE || job.height % job.shrink || job.quality > 100)
		return -EINVAL;

	mutex_lock(&img->lock);
	ret = aurora_image_run(img, &job);
	mutex_unlock(&img->lock);
	if (!ret && copy_to_user((void __user *)arg, &job, sizeof(job)))
		ret = -EFAULT;
	return ret;
}

static const struct file_operations aurora_image_fops = {
	.owner		= THIS_MODULE,
	.unlocked_ioctl	= aurora_image_ioctl,
};

static int aurora_image_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct aurora_image *img;
	int irq, ret;

	img = devm_kzalloc(dev, sizeof(*img), GFP_KERNEL);
	if (!img)
		return -ENOMEM;
	img->dev = dev;
	img->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(img->regs))
		return PTR_ERR(img->regs);
	if (readl(img->regs + IMG_ID) != IMG_ID_VALUE)
		return dev_err_probe(dev, -ENODEV, "no Aurora image block here\n");
	mutex_init(&img->lock);
	init_completion(&img->done);
	ret = of_reserved_mem_device_init(dev);
	if (ret)
		return dev_err_probe(dev, ret, "no memory-region\n");

	irq = platform_get_irq(pdev, 0);
	if (irq < 0)
		return irq;
	ret = devm_request_irq(dev, irq, aurora_image_irq, 0, "aurora-image", img);
	if (ret)
		return ret;

	img->misc.minor = MISC_DYNAMIC_MINOR;
	img->misc.name = "aurora-image";
	img->misc.fops = &aurora_image_fops;
	img->misc.parent = dev;
	ret = misc_register(&img->misc);
	if (ret)
		return ret;
	dev_info(dev, "image block ready\n");
	return 0;
}

static const struct of_device_id aurora_image_of_match[] = {
	{ .compatible = "aurora,g1-image" },
	{ }
};

static struct platform_driver aurora_image_driver = {
	.probe	= aurora_image_probe,
	.driver	= {
		.name			= "aurora-image",
		.of_match_table		= aurora_image_of_match,
		.suppress_bind_attrs	= true,
	},
};
builtin_platform_driver(aurora_image_driver);
