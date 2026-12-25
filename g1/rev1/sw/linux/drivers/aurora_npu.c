// SPDX-License-Identifier: GPL-2.0
/*
 * Aurora-Nano NPU driver: one ioctl runs one matrix-vector product and sleeps
 * until the completion interrupt. Jobs from different processes are serialised.
 */
#include <linux/completion.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/platform_device.h>
#include <linux/slab.h>
#include <linux/uaccess.h>
#include "aurora_uapi.h"

#define NPU_W		0x000
#define NPU_X		0x800
#define NPU_Y		0xC00
#define NPU_ACC		0xD00
#define NPU_CTRL	0xF00	/* start | relu << 2 | rows << 8 | chunks << 16 | shift << 24 */
#define NPU_WBASE	0xF04
#define NPU_IRQ_EN	0xF08
#define NPU_ID		0xF0C

struct aurora_npu {
	void __iomem *regs;
	struct miscdevice misc;
	struct mutex lock;
	struct completion done;
};

static irqreturn_t aurora_npu_irq(int irq, void *data)
{
	struct aurora_npu *npu = data;

	/* DONE stays set until the next start, so drop the enable instead */
	writel(0, npu->regs + NPU_IRQ_EN);
	complete(&npu->done);
	return IRQ_HANDLED;
}

static void npu_write(struct aurora_npu *npu, u32 off, const void *src, size_t n)
{
	__iowrite32_copy(npu->regs + off, src, DIV_ROUND_UP(n, 4));
}

static int aurora_npu_run(struct aurora_npu *npu, struct aurora_npu_job *job)
{
	int ret = 0;

	if (!job->rows || job->rows > 32 || !job->cols || job->cols > 64 ||
	    job->cols % 8 || job->rows * job->cols > sizeof(job->w) ||
	    job->shift > 31 || job->relu > 1)
		return -EINVAL;

	mutex_lock(&npu->lock);
	reinit_completion(&npu->done);
	npu_write(npu, NPU_W, job->w, job->rows * job->cols);
	npu_write(npu, NPU_X, job->x, job->cols);
	writel(0, npu->regs + NPU_WBASE);
	writel(1 | job->relu << 2 | job->rows << 8 | (job->cols / 8) << 16 |
	       job->shift << 24, npu->regs + NPU_CTRL);
	writel(1, npu->regs + NPU_IRQ_EN);
	if (!wait_for_completion_timeout(&npu->done, HZ)) {
		writel(0, npu->regs + NPU_IRQ_EN);
		ret = -ETIMEDOUT;
	} else {
		__ioread32_copy(job->acc, npu->regs + NPU_ACC, job->rows);
		__ioread32_copy(job->y, npu->regs + NPU_Y, DIV_ROUND_UP(job->rows, 4));
	}
	mutex_unlock(&npu->lock);
	return ret;
}

static long aurora_npu_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	struct aurora_npu *npu = container_of(file->private_data, struct aurora_npu, misc);
	struct aurora_npu_job *job;
	int ret;

	if (cmd != AURORA_NPU_RUN)
		return -ENOTTY;
	job = memdup_user((void __user *)arg, sizeof(*job));
	if (IS_ERR(job))
		return PTR_ERR(job);
	ret = aurora_npu_run(npu, job);
	if (!ret && copy_to_user((void __user *)arg, job, sizeof(*job)))
		ret = -EFAULT;
	kfree(job);
	return ret;
}

static const struct file_operations aurora_npu_fops = {
	.owner		= THIS_MODULE,
	.unlocked_ioctl	= aurora_npu_ioctl,
};

static int aurora_npu_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct aurora_npu *npu;
	int irq, ret;

	npu = devm_kzalloc(dev, sizeof(*npu), GFP_KERNEL);
	if (!npu)
		return -ENOMEM;
	npu->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(npu->regs))
		return PTR_ERR(npu->regs);
	if (readl(npu->regs + NPU_ID) >> 24 != 0xA5)
		return dev_err_probe(dev, -ENODEV, "no Aurora NPU here\n");
	mutex_init(&npu->lock);
	init_completion(&npu->done);
	writel(0, npu->regs + NPU_IRQ_EN);

	irq = platform_get_irq(pdev, 0);
	if (irq < 0)
		return irq;
	ret = devm_request_irq(dev, irq, aurora_npu_irq, 0, "aurora-npu", npu);
	if (ret)
		return ret;

	npu->misc.minor = MISC_DYNAMIC_MINOR;
	npu->misc.name = "aurora-npu";
	npu->misc.fops = &aurora_npu_fops;
	npu->misc.parent = dev;
	ret = misc_register(&npu->misc);
	if (ret)
		return ret;
	dev_info(dev, "Aurora-Nano NPU ready\n");
	return 0;
}

static const struct of_device_id aurora_npu_of_match[] = {
	{ .compatible = "aurora,g1-npu" },
	{ }
};

/* Built in and never unbound: the misc device lives as long as the system. */
static struct platform_driver aurora_npu_driver = {
	.probe	= aurora_npu_probe,
	.driver	= {
		.name			= "aurora-npu",
		.of_match_table		= aurora_npu_of_match,
		.suppress_bind_attrs	= true,
	},
};
builtin_platform_driver(aurora_npu_driver);
