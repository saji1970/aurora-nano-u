// SPDX-License-Identifier: GPL-2.0
/*
 * Aurora NPU2 driver (/dev/aurora-npu2). An open file holds one network:
 * AURORA_NPU2_LOAD hands over its command list and weights, AURORA_NPU2_RUN runs
 * it on one input. The engine reads and writes RAM by itself, so every command is
 * checked here and its RAM offset turned into a bus address; user space cannot
 * change the list afterwards.
 *
 * The engine's picture memory is not cleared between networks of different users.
 */
#include <linux/bitfield.h>
#include <linux/completion.h>
#include <linux/dma-mapping.h>
#include <linux/fs.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/miscdevice.h>
#include <linux/module.h>
#include <linux/mutex.h>
#include <linux/of.h>
#include <linux/of_reserved_mem.h>
#include <linux/platform_device.h>
#include <linux/slab.h>
#include <linux/uaccess.h>
#include "aurora_uapi.h"

#define NPU2_CTRL	0x00
#define  CTRL_START	BIT(0)
#define  CTRL_IRQ	BIT(1)
#define NPU2_STATUS	0x04
#define  STATUS_BUSY	BIT(0)
#define  STATUS_DONE	BIT(1)
#define  STATUS_BAD	BIT(2)
#define NPU2_LIST	0x08
#define NPU2_CYCLES	0x0C
#define NPU2_ACTIVE	0x10
#define NPU2_ID		0x14
#define  NPU2_ID_VALUE	0x4E505532

#define MAX_NET		SZ_4M		/* commands, weights, input, output, scratch */
#define WORDS		8192		/* picture memory, 8 bytes each */

/* one command, see g1_npu2.sv */
enum { OP_END, OP_LOAD, OP_STORE, OP_CONV, OP_DEPTHWISE };
struct npu2_cmd {
	__le64 w[8];
};
#define W0_OP		GENMASK_ULL(3, 0)
#define W0_RGB565	BIT_ULL(4)
#define W0_KERNEL	GENMASK_ULL(42, 40)
#define W0_STRIDE	GENMASK_ULL(45, 44)
#define W1_OUT_WIDTH	GENMASK_ULL(40, 32)
#define W1_OUT_HEIGHT	GENMASK_ULL(56, 48)
#define W2_IN_WORDS	GENMASK_ULL(5, 0)
#define W2_GROUPS	GENMASK_ULL(13, 8)

struct aurora_npu2 {
	void __iomem *regs;
	struct device *dev;
	struct miscdevice misc;
	struct mutex lock;		/* the engine */
	struct completion done;
};

struct npu2_net {
	struct aurora_npu2 *npu;
	struct mutex lock;		/* this network */
	void *buf;
	dma_addr_t dma;
	size_t size;
	struct aurora_npu2_net info;
};

static irqreturn_t aurora_npu2_irq(int irq, void *data)
{
	struct aurora_npu2 *npu = data;

	if (!(readl(npu->regs + NPU2_STATUS) & STATUS_DONE))
		return IRQ_NONE;
	writel(0, npu->regs + NPU2_CTRL);	/* STATUS stays for the caller */
	complete(&npu->done);
	return IRQ_HANDLED;
}

static bool inside(u64 at, u64 len, u64 from, u64 size)
{
	return at >= from && at + len <= from + size;
}

/* Check the commands and add the bus address of the buffer to their offsets. */
static int npu2_check(struct npu2_net *net, const struct aurora_npu2_net *info)
{
	struct npu2_cmd *c = net->buf;
	u32 n;

	for (n = 0; (n + 1) * sizeof(*c) <= info->image_bytes; n++, c++) {
		u64 w0 = le64_to_cpu(c->w[0]), w1 = le64_to_cpu(c->w[1]), w2 = le64_to_cpu(c->w[2]);
		u64 at = le64_to_cpu(c->w[4]), count = le64_to_cpu(c->w[5]), k, entries, bytes;

		if (at > MAX_NET || at % 8 || count > WORDS)
			return -EINVAL;
		switch (FIELD_GET(W0_OP, w0)) {
		case OP_END:
			return 0;
		case OP_LOAD:
			bytes = w0 & W0_RGB565 ? DIV_ROUND_UP(count, 4) * 8 : count * 8;
			if (!count || !inside(at, bytes, 0, net->size))
				return -EINVAL;
			break;
		case OP_STORE:
			if (!count || !inside(at, count * 8, info->out_offset, (u64)info->out_bytes + info->scratch_bytes))
				return -EINVAL;
			break;
		case OP_CONV:
		case OP_DEPTHWISE:
			k = FIELD_GET(W0_KERNEL, w0);
			entries = k * k;
			if (FIELD_GET(W0_OP, w0) == OP_CONV)
				entries *= FIELD_GET(W2_IN_WORDS, w2);
			if (!entries || entries > 32 || !FIELD_GET(W0_STRIDE, w0) ||
			    !FIELD_GET(W1_OUT_WIDTH, w1) || !FIELD_GET(W1_OUT_HEIGHT, w1) ||
			    !FIELD_GET(W2_GROUPS, w2))
				return -EINVAL;
			bytes = FIELD_GET(W0_OP, w0) == OP_CONV ? entries * 64 : entries * 8;
			bytes = (bytes + 9 * 8) * FIELD_GET(W2_GROUPS, w2);
			if (!inside(at, bytes, 0, info->image_bytes))
				return -EINVAL;
			break;
		default:
			return -EINVAL;
		}
		c->w[4] = cpu_to_le64(at + net->dma);
	}
	return -EINVAL;				/* no end */
}

static void npu2_drop(struct npu2_net *net)
{
	if (net->buf)
		dma_free_coherent(net->npu->dev, net->size, net->buf, net->dma);
	net->buf = NULL;
}

static int npu2_load(struct npu2_net *net, const struct aurora_npu2_net *info)
{
	u64 in_end = (u64)info->in_offset + info->in_bytes;
	u64 out_end = (u64)info->out_offset + info->out_bytes + info->scratch_bytes;
	int ret;

	if (!info->image_bytes || !info->in_bytes || !info->out_bytes ||
	    info->in_offset % 8 || info->out_offset % 8 || info->out_bytes % 8 ||
	    info->in_offset < info->image_bytes || info->out_offset < in_end || out_end > MAX_NET)
		return -EINVAL;
	npu2_drop(net);
	net->size = PAGE_ALIGN(out_end);
	net->buf = dma_alloc_coherent(net->npu->dev, net->size, &net->dma, GFP_KERNEL);
	if (!net->buf)
		return -ENOMEM;
	if (copy_from_user(net->buf, u64_to_user_ptr(info->image), info->image_bytes))
		ret = -EFAULT;
	else
		ret = npu2_check(net, info);
	if (ret)
		npu2_drop(net);
	else
		net->info = *info;
	return ret;
}

static int npu2_run(struct npu2_net *net, struct aurora_npu2_run *run)
{
	struct aurora_npu2 *npu = net->npu;
	u32 status;
	int ret = 0;

	if (!net->buf)
		return -ENODATA;
	if (copy_from_user(net->buf + net->info.in_offset, u64_to_user_ptr(run->in), net->info.in_bytes))
		return -EFAULT;

	mutex_lock(&npu->lock);
	if (readl(npu->regs + NPU2_STATUS) & STATUS_BUSY) {	/* a run that timed out */
		ret = -EIO;
		goto out;
	}
	reinit_completion(&npu->done);
	writel(net->dma, npu->regs + NPU2_LIST);
	writel(CTRL_START | CTRL_IRQ, npu->regs + NPU2_CTRL);
	if (!wait_for_completion_timeout(&npu->done, 2 * HZ)) {
		dev_err(npu->dev, "no answer\n");
		writel(0, npu->regs + NPU2_CTRL);
		if (readl(npu->regs + NPU2_STATUS) & STATUS_BUSY)
			net->buf = NULL;	/* the engine may still write: this memory is lost */
		ret = -ETIMEDOUT;
		goto out;
	}
	status = readl(npu->regs + NPU2_STATUS);
	run->cycles = readl(npu->regs + NPU2_CYCLES);
	run->active = readl(npu->regs + NPU2_ACTIVE);
	if (status & STATUS_BAD)
		ret = -EIO;
out:
	mutex_unlock(&npu->lock);
	if (!ret && copy_to_user(u64_to_user_ptr(run->out), net->buf + net->info.out_offset, net->info.out_bytes))
		ret = -EFAULT;
	return ret;
}

static long aurora_npu2_ioctl(struct file *file, unsigned int cmd, unsigned long arg)
{
	struct npu2_net *net = file->private_data;
	void __user *p = (void __user *)arg;
	struct aurora_npu2_net info;
	struct aurora_npu2_run run;
	int ret;

	switch (cmd) {
	case AURORA_NPU2_LOAD:
		if (copy_from_user(&info, p, sizeof(info)))
			return -EFAULT;
		mutex_lock(&net->lock);
		ret = npu2_load(net, &info);
		mutex_unlock(&net->lock);
		return ret;
	case AURORA_NPU2_RUN:
		if (copy_from_user(&run, p, sizeof(run)))
			return -EFAULT;
		mutex_lock(&net->lock);
		ret = npu2_run(net, &run);
		mutex_unlock(&net->lock);
		if (!ret && copy_to_user(p, &run, sizeof(run)))
			ret = -EFAULT;
		return ret;
	default:
		return -ENOTTY;
	}
}

static int aurora_npu2_open(struct inode *inode, struct file *file)
{
	struct npu2_net *net = kzalloc(sizeof(*net), GFP_KERNEL);

	if (!net)
		return -ENOMEM;
	net->npu = container_of(file->private_data, struct aurora_npu2, misc);
	mutex_init(&net->lock);
	file->private_data = net;
	return 0;
}

static int aurora_npu2_release(struct inode *inode, struct file *file)
{
	npu2_drop(file->private_data);
	kfree(file->private_data);
	return 0;
}

static const struct file_operations aurora_npu2_fops = {
	.owner		= THIS_MODULE,
	.open		= aurora_npu2_open,
	.release	= aurora_npu2_release,
	.unlocked_ioctl	= aurora_npu2_ioctl,
};

static int aurora_npu2_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct aurora_npu2 *npu;
	int irq, ret;

	npu = devm_kzalloc(dev, sizeof(*npu), GFP_KERNEL);
	if (!npu)
		return -ENOMEM;
	npu->dev = dev;
	npu->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(npu->regs))
		return PTR_ERR(npu->regs);
	if (readl(npu->regs + NPU2_ID) != NPU2_ID_VALUE)
		return dev_err_probe(dev, -ENODEV, "no Aurora NPU2 here\n");
	mutex_init(&npu->lock);
	init_completion(&npu->done);
	ret = of_reserved_mem_device_init(dev);
	if (ret)
		return dev_err_probe(dev, ret, "no memory-region\n");

	irq = platform_get_irq(pdev, 0);
	if (irq < 0)
		return irq;
	ret = devm_request_irq(dev, irq, aurora_npu2_irq, 0, "aurora-npu2", npu);
	if (ret)
		return ret;

	npu->misc.minor = MISC_DYNAMIC_MINOR;
	npu->misc.name = "aurora-npu2";
	npu->misc.fops = &aurora_npu2_fops;
	npu->misc.parent = dev;
	ret = misc_register(&npu->misc);
	if (ret)
		return ret;
	dev_info(dev, "NPU2 ready\n");
	return 0;
}

static const struct of_device_id aurora_npu2_of_match[] = {
	{ .compatible = "aurora,g1-npu2" },
	{ }
};

static struct platform_driver aurora_npu2_driver = {
	.probe	= aurora_npu2_probe,
	.driver	= {
		.name			= "aurora-npu2",
		.of_match_table		= aurora_npu2_of_match,
		.suppress_bind_attrs	= true,
	},
};
builtin_platform_driver(aurora_npu2_driver);
