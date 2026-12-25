// SPDX-License-Identifier: GPL-2.0
/*
 * Aurora G1 eMMC host controller: the built-in storage. Registers are described
 * in rtl/g1r1_emmc.sv. One DMA segment per request; the controller times out
 * by itself on every wait, so an interrupt always comes.
 */
#include <linux/delay.h>
#include <linux/dma-mapping.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/mmc/host.h>
#include <linux/mmc/mmc.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/platform_device.h>

#define EMMC_CLKDIV	0x00
#define EMMC_CFG	0x04
#define  CFG_8BIT	BIT(0)
#define  CFG_RESET	BIT(1)
#define  CFG_ABORT	BIT(2)
#define EMMC_ARG	0x08
#define EMMC_CMD	0x0C
#define  CMD_RESP(t)	((t) << 6)
#define  CMD_DATA	BIT(8)
#define  CMD_READ	BIT(9)
#define  CMD_BUSY	BIT(10)
#define EMMC_BLOCKS	0x10
#define EMMC_DMA	0x14
#define EMMC_STATUS	0x18
#define  ST_CMD		BIT(0)
#define  ST_DATA	BIT(1)
#define  ST_CMD_TIMEOUT	BIT(2)
#define  ST_CMD_CRC	BIT(3)
#define  ST_DATA_TIMEOUT BIT(4)
#define  ST_DATA_CRC	BIT(5)
#define  ST_ALL		GENMASK(5, 0)
#define EMMC_IRQEN	0x1C
#define EMMC_RESP(i)	(0x20 + 4 * (i))
#define EMMC_TIMEOUT	0x30
#define EMMC_ID		0x34
#define  EMMC_ID_VALUE	0x454D4331

#define BUS_TIMEOUT_MS	5000

struct aurora_mmc {
	void __iomem *regs;
	struct mmc_host *mmc;
	u32 clk_hz, cfg;
	struct mmc_request *mrq;
	struct mmc_command *cmd;
};

static void aurora_mmc_start(struct aurora_mmc *h, struct mmc_command *cmd)
{
	struct mmc_data *data = cmd->data;
	u32 c = cmd->opcode, irq = ST_CMD;

	if (cmd->flags & MMC_RSP_136)
		c |= CMD_RESP(2);
	else if (cmd->flags & MMC_RSP_PRESENT)
		c |= CMD_RESP(cmd->flags & MMC_RSP_CRC ? 1 : 3);
	if (data) {
		writel(data->blocks, h->regs + EMMC_BLOCKS);
		writel(sg_dma_address(data->sg), h->regs + EMMC_DMA);
		c |= CMD_DATA | (data->flags & MMC_DATA_READ ? CMD_READ : 0);
		irq = ST_DATA;
	} else if (cmd->flags & MMC_RSP_BUSY) {
		c |= CMD_BUSY;
		irq = ST_DATA;
	}
	h->cmd = cmd;
	writel(ST_ALL, h->regs + EMMC_STATUS);
	writel(cmd->arg, h->regs + EMMC_ARG);
	writel(irq | ST_CMD_TIMEOUT | ST_CMD_CRC, h->regs + EMMC_IRQEN);
	writel(c, h->regs + EMMC_CMD);
}

static irqreturn_t aurora_mmc_irq(int irq, void *p)
{
	struct aurora_mmc *h = p;
	struct mmc_command *cmd = h->cmd;
	struct mmc_request *mrq = h->mrq;
	u32 st = readl(h->regs + EMMC_STATUS);

	if (!(st & readl(h->regs + EMMC_IRQEN)) || !cmd)
		return IRQ_NONE;
	writel(0, h->regs + EMMC_IRQEN);
	h->cmd = NULL;

	if (st & ST_CMD_TIMEOUT)
		cmd->error = -ETIMEDOUT;
	else if (st & ST_CMD_CRC)
		cmd->error = -EILSEQ;
	if (cmd->error)			/* the data side may still be waiting */
		writel(h->cfg | CFG_ABORT, h->regs + EMMC_CFG);

	if (cmd->flags & MMC_RSP_136)
		for (int i = 0; i < 4; i++)
			cmd->resp[i] = readl(h->regs + EMMC_RESP(3 - i));
	else
		cmd->resp[0] = readl(h->regs + EMMC_RESP(0));

	if (cmd->data) {
		struct mmc_data *data = cmd->data;

		if (st & ST_DATA_TIMEOUT)
			data->error = -ETIMEDOUT;
		else if (st & ST_DATA_CRC)
			data->error = -EILSEQ;
		if (!data->error && !cmd->error)
			data->bytes_xfered = data->blocks * data->blksz;
	} else if (!cmd->error && (st & ST_DATA_TIMEOUT)) {
		cmd->error = -ETIMEDOUT;
	}

	if (cmd == mrq->sbc && !cmd->error) {
		aurora_mmc_start(h, mrq->cmd);
		return IRQ_HANDLED;
	}
	if (cmd == mrq->cmd && cmd->data && mrq->stop && (!mrq->sbc || cmd->error || cmd->data->error)) {
		aurora_mmc_start(h, mrq->stop);
		return IRQ_HANDLED;
	}
	return IRQ_WAKE_THREAD;
}

static irqreturn_t aurora_mmc_done(int irq, void *p)
{
	struct aurora_mmc *h = p;
	struct mmc_request *mrq = h->mrq;

	if (mrq->data)
		dma_unmap_sg(mmc_dev(h->mmc), mrq->data->sg, 1, mmc_get_dma_dir(mrq->data));
	h->mrq = NULL;
	mmc_request_done(h->mmc, mrq);
	return IRQ_HANDLED;
}

static void aurora_mmc_request(struct mmc_host *mmc, struct mmc_request *mrq)
{
	struct aurora_mmc *h = mmc_priv(mmc);
	struct mmc_data *data = mrq->data;

	if (data && (data->sg_len != 1 || data->blksz != 512 || data->sg->offset % 8 ||
		     dma_map_sg(mmc_dev(mmc), data->sg, 1, mmc_get_dma_dir(data)) != 1)) {
		data->error = -EINVAL;
		mmc_request_done(mmc, mrq);
		return;
	}
	h->mrq = mrq;
	aurora_mmc_start(h, mrq->sbc ?: mrq->cmd);
}

static void aurora_mmc_set_ios(struct mmc_host *mmc, struct mmc_ios *ios)
{
	struct aurora_mmc *h = mmc_priv(mmc);

	h->cfg = ios->bus_width == MMC_BUS_WIDTH_8 ? CFG_8BIT : 0;
	if (ios->power_mode == MMC_POWER_OFF)
		h->cfg |= CFG_RESET;
	writel(h->cfg, h->regs + EMMC_CFG);
	if (ios->clock) {
		u32 div = clamp_t(u32, DIV_ROUND_UP(h->clk_hz, 2 * ios->clock), 1, 256);

		mmc->actual_clock = h->clk_hz / (2 * div);
		writel(div - 1, h->regs + EMMC_CLKDIV);
		writel(mmc->actual_clock / 1000 * BUS_TIMEOUT_MS, h->regs + EMMC_TIMEOUT);
	}
	if (ios->power_mode == MMC_POWER_UP)
		usleep_range(200, 300);		/* after the chip's reset */
}

static const struct mmc_host_ops aurora_mmc_ops = {
	.request	= aurora_mmc_request,
	.set_ios	= aurora_mmc_set_ios,
};

static int aurora_mmc_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct aurora_mmc *h;
	struct mmc_host *mmc;
	int irq, ret;

	mmc = devm_mmc_alloc_host(dev, sizeof(*h));
	if (!mmc)
		return -ENOMEM;
	h = mmc_priv(mmc);
	h->mmc = mmc;
	h->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(h->regs))
		return PTR_ERR(h->regs);
	if (readl(h->regs + EMMC_ID) != EMMC_ID_VALUE)
		return dev_err_probe(dev, -ENODEV, "no Aurora eMMC controller here\n");
	ret = of_property_read_u32(dev->of_node, "clock-frequency", &h->clk_hz);
	if (ret)
		return dev_err_probe(dev, ret, "clock-frequency missing\n");
	ret = dma_set_mask_and_coherent(dev, DMA_BIT_MASK(32));
	if (ret)
		return ret;

	mmc->ops = &aurora_mmc_ops;
	mmc->f_min = DIV_ROUND_UP(h->clk_hz, 512);
	mmc->f_max = h->clk_hz / 2;
	mmc->ocr_avail = MMC_VDD_32_33 | MMC_VDD_33_34;
	mmc->caps = MMC_CAP_CMD23 | MMC_CAP_WAIT_WHILE_BUSY;
	mmc->max_busy_timeout = BUS_TIMEOUT_MS;
	mmc->max_segs = 1;
	mmc->max_blk_size = 512;
	mmc->max_blk_count = 1024;
	mmc->max_req_size = mmc->max_seg_size = 512 * 1024;
	ret = mmc_of_parse(mmc);
	if (ret)
		return ret;

	writel(0, h->regs + EMMC_IRQEN);
	writel(CFG_ABORT, h->regs + EMMC_CFG);
	irq = platform_get_irq(pdev, 0);
	if (irq < 0)
		return irq;
	ret = devm_request_threaded_irq(dev, irq, aurora_mmc_irq, aurora_mmc_done, 0, "aurora-emmc", h);
	if (ret)
		return ret;
	return mmc_add_host(mmc);
}

static const struct of_device_id aurora_mmc_of_match[] = {
	{ .compatible = "aurora,g1-emmc" },
	{ }
};

/* Built in and never unbound: the system runs from this storage. */
static struct platform_driver aurora_mmc_driver = {
	.probe	= aurora_mmc_probe,
	.driver	= {
		.name			= "aurora-emmc",
		.of_match_table		= aurora_mmc_of_match,
		.suppress_bind_attrs	= true,
		.probe_type		= PROBE_PREFER_ASYNCHRONOUS,
	},
};
builtin_platform_driver(aurora_mmc_driver);
