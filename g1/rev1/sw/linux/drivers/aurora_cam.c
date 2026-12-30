// SPDX-License-Identifier: GPL-2.0
/*
 * Aurora G1 camera capture: a V4L2 capture device (/dev/video0) using videobuf2.
 * The hardware takes one queued buffer at a time and skips frames while none
 * is queued. The sensor's fixed format comes from the device tree; a sensor
 * driver (I2C) sits in front of this on a real board.
 */
#include <linux/delay.h>
#include <linux/interrupt.h>
#include <linux/io.h>
#include <linux/module.h>
#include <linux/of.h>
#include <linux/of_reserved_mem.h>
#include <linux/platform_device.h>
#include <media/v4l2-device.h>
#include <media/v4l2-ioctl.h>
#include <media/videobuf2-dma-contig.h>

#define CAM_CTRL	0x00
#define  CTRL_ENABLE	BIT(0)
#define  CTRL_IRQ	BIT(1)
#define  CTRL_XCLK	BIT(2)	/* clock for the sensor */
#define CAM_STATUS	0x04
#define  STATUS_DONE	BIT(0)
#define  STATUS_OVERFLOW BIT(1)
#define  STATUS_DROP	BIT(2)
#define  STATUS_ACTIVE	BIT(9)
#define CAM_NEXT	0x08
#define CAM_LIMIT	0x0C
#define CAM_BYTES	0x14
#define CAM_ID		0x1C
#define  CAM_ID_VALUE	0x43414D31

struct aurora_buf {
	struct vb2_v4l2_buffer vb;	/* must be first */
	struct list_head node;
};

struct aurora_cam {
	void __iomem *regs;
	struct device *dev;
	struct v4l2_device v4l2;
	struct video_device vdev;
	struct vb2_queue queue;
	struct mutex lock;
	spinlock_t qlock;		/* pending, cur, sequence */
	struct list_head pending;
	struct aurora_buf *cur;		/* owned by the hardware */
	u32 width, height, sequence;
	bool overflow;
};

static u32 cam_size(struct aurora_cam *cam)
{
	return cam->width * cam->height * 2;
}

/* qlock held */
static void cam_start_next(struct aurora_cam *cam)
{
	if (cam->cur || list_empty(&cam->pending))
		return;
	cam->cur = list_first_entry(&cam->pending, struct aurora_buf, node);
	list_del(&cam->cur->node);
	writel(vb2_dma_contig_plane_dma_addr(&cam->cur->vb.vb2_buf, 0), cam->regs + CAM_NEXT);
}

static irqreturn_t aurora_cam_irq(int irq, void *data)
{
	struct aurora_cam *cam = data;
	u32 st = readl(cam->regs + CAM_STATUS);
	struct aurora_buf *buf;

	if (!(st & (STATUS_DONE | STATUS_OVERFLOW)))
		return IRQ_NONE;
	writel(st & (STATUS_DONE | STATUS_OVERFLOW | STATUS_DROP), cam->regs + CAM_STATUS);

	spin_lock(&cam->qlock);
	if (st & STATUS_OVERFLOW)
		cam->overflow = true;	/* the frame in flight has lost data */
	buf = cam->cur;
	if ((st & STATUS_DONE) && buf) {
		u32 n = readl(cam->regs + CAM_BYTES);
		bool ok = n == cam_size(cam) && !cam->overflow;

		cam->cur = NULL;
		cam->overflow = false;
		buf->vb.vb2_buf.timestamp = ktime_get_ns();
		buf->vb.sequence = cam->sequence++;
		buf->vb.field = V4L2_FIELD_NONE;
		vb2_set_plane_payload(&buf->vb.vb2_buf, 0, n);
		vb2_buffer_done(&buf->vb.vb2_buf, ok ? VB2_BUF_STATE_DONE : VB2_BUF_STATE_ERROR);
		cam_start_next(cam);
	}
	spin_unlock(&cam->qlock);
	return IRQ_HANDLED;
}

/* ------------------------------------------------------------ buffer queue */
static int cam_queue_setup(struct vb2_queue *q, unsigned int *nbufs, unsigned int *nplanes,
			   unsigned int sizes[], struct device *alloc_devs[])
{
	struct aurora_cam *cam = vb2_get_drv_priv(q);

	if (*nplanes)
		return sizes[0] < cam_size(cam) ? -EINVAL : 0;
	*nplanes = 1;
	sizes[0] = cam_size(cam);
	return 0;
}

static int cam_buf_prepare(struct vb2_buffer *vb)
{
	struct aurora_cam *cam = vb2_get_drv_priv(vb->vb2_queue);

	return vb2_plane_size(vb, 0) < cam_size(cam) ? -EINVAL : 0;
}

static void cam_buf_queue(struct vb2_buffer *vb)
{
	struct aurora_cam *cam = vb2_get_drv_priv(vb->vb2_queue);
	struct aurora_buf *buf = container_of(to_vb2_v4l2_buffer(vb), struct aurora_buf, vb);
	unsigned long flags;

	spin_lock_irqsave(&cam->qlock, flags);
	list_add_tail(&buf->node, &cam->pending);
	if (vb2_start_streaming_called(vb->vb2_queue))
		cam_start_next(cam);
	spin_unlock_irqrestore(&cam->qlock, flags);
}

static int cam_start_streaming(struct vb2_queue *q, unsigned int count)
{
	struct aurora_cam *cam = vb2_get_drv_priv(q);
	unsigned long flags;

	spin_lock_irqsave(&cam->qlock, flags);
	cam->sequence = 0;
	cam->overflow = false;
	writel(cam_size(cam), cam->regs + CAM_LIMIT);
	writel(STATUS_DONE | STATUS_OVERFLOW | STATUS_DROP, cam->regs + CAM_STATUS);
	/* NEXT only queues while the capture engine is enabled */
	writel(CTRL_ENABLE | CTRL_IRQ | CTRL_XCLK, cam->regs + CAM_CTRL);
	cam_start_next(cam);
	spin_unlock_irqrestore(&cam->qlock, flags);
	return 0;
}

static void cam_stop_streaming(struct vb2_queue *q)
{
	struct aurora_cam *cam = vb2_get_drv_priv(q);
	struct aurora_buf *buf, *tmp;
	unsigned long flags;
	int i;

	writel(0, cam->regs + CAM_CTRL);
	/* the last few words drain in well under a microsecond */
	for (i = 0; i < 100 && (readl(cam->regs + CAM_STATUS) & STATUS_ACTIVE); i++)
		udelay(1);

	spin_lock_irqsave(&cam->qlock, flags);
	if (cam->cur)
		vb2_buffer_done(&cam->cur->vb.vb2_buf, VB2_BUF_STATE_ERROR);
	cam->cur = NULL;
	list_for_each_entry_safe(buf, tmp, &cam->pending, node) {
		list_del(&buf->node);
		vb2_buffer_done(&buf->vb.vb2_buf, VB2_BUF_STATE_ERROR);
	}
	spin_unlock_irqrestore(&cam->qlock, flags);
}

static const struct vb2_ops cam_vb2_ops = {
	.queue_setup		= cam_queue_setup,
	.buf_prepare		= cam_buf_prepare,
	.buf_queue		= cam_buf_queue,
	.start_streaming	= cam_start_streaming,
	.stop_streaming		= cam_stop_streaming,
	.wait_prepare		= vb2_ops_wait_prepare,
	.wait_finish		= vb2_ops_wait_finish,
};

/* ------------------------------------------------------------ V4L2 ioctls */
static int cam_querycap(struct file *file, void *priv, struct v4l2_capability *cap)
{
	strscpy(cap->driver, "aurora-cam", sizeof(cap->driver));
	strscpy(cap->card, "Aurora G1 camera", sizeof(cap->card));
	return 0;
}

static int cam_enum_fmt(struct file *file, void *priv, struct v4l2_fmtdesc *f)
{
	if (f->index)
		return -EINVAL;
	f->pixelformat = V4L2_PIX_FMT_RGB565;
	return 0;
}

static int cam_fmt(struct file *file, void *priv, struct v4l2_format *f)
{
	struct aurora_cam *cam = video_drvdata(file);

	/* one format, so get, set and try all answer with it */
	f->fmt.pix.width = cam->width;
	f->fmt.pix.height = cam->height;
	f->fmt.pix.pixelformat = V4L2_PIX_FMT_RGB565;
	f->fmt.pix.field = V4L2_FIELD_NONE;
	f->fmt.pix.bytesperline = cam->width * 2;
	f->fmt.pix.sizeimage = cam_size(cam);
	f->fmt.pix.colorspace = V4L2_COLORSPACE_SRGB;
	return 0;
}

static int cam_enum_input(struct file *file, void *priv, struct v4l2_input *i)
{
	if (i->index)
		return -EINVAL;
	i->type = V4L2_INPUT_TYPE_CAMERA;
	strscpy(i->name, "Camera", sizeof(i->name));
	return 0;
}

static int cam_g_input(struct file *file, void *priv, unsigned int *i)
{
	*i = 0;
	return 0;
}

static int cam_s_input(struct file *file, void *priv, unsigned int i)
{
	return i ? -EINVAL : 0;
}

static const struct v4l2_ioctl_ops cam_ioctl_ops = {
	.vidioc_querycap		= cam_querycap,
	.vidioc_enum_fmt_vid_cap	= cam_enum_fmt,
	.vidioc_g_fmt_vid_cap		= cam_fmt,
	.vidioc_s_fmt_vid_cap		= cam_fmt,
	.vidioc_try_fmt_vid_cap		= cam_fmt,
	.vidioc_enum_input		= cam_enum_input,
	.vidioc_g_input			= cam_g_input,
	.vidioc_s_input			= cam_s_input,
	.vidioc_reqbufs			= vb2_ioctl_reqbufs,
	.vidioc_create_bufs		= vb2_ioctl_create_bufs,
	.vidioc_querybuf		= vb2_ioctl_querybuf,
	.vidioc_qbuf			= vb2_ioctl_qbuf,
	.vidioc_dqbuf			= vb2_ioctl_dqbuf,
	.vidioc_expbuf			= vb2_ioctl_expbuf,
	.vidioc_streamon		= vb2_ioctl_streamon,
	.vidioc_streamoff		= vb2_ioctl_streamoff,
};

static const struct v4l2_file_operations cam_fops = {
	.owner		= THIS_MODULE,
	.open		= v4l2_fh_open,
	.release	= vb2_fop_release,
	.unlocked_ioctl	= video_ioctl2,
	.mmap		= vb2_fop_mmap,
	.poll		= vb2_fop_poll,
	.read		= vb2_fop_read,
};

static int aurora_cam_probe(struct platform_device *pdev)
{
	struct device *dev = &pdev->dev;
	struct aurora_cam *cam;
	struct vb2_queue *q;
	int irq, ret;

	cam = devm_kzalloc(dev, sizeof(*cam), GFP_KERNEL);
	if (!cam)
		return -ENOMEM;
	cam->dev = dev;
	mutex_init(&cam->lock);
	spin_lock_init(&cam->qlock);
	INIT_LIST_HEAD(&cam->pending);
	if (of_property_read_u32(dev->of_node, "aurora,width", &cam->width) ||
	    of_property_read_u32(dev->of_node, "aurora,height", &cam->height))
		return dev_err_probe(dev, -EINVAL, "aurora,width or aurora,height missing\n");

	cam->regs = devm_platform_ioremap_resource(pdev, 0);
	if (IS_ERR(cam->regs))
		return PTR_ERR(cam->regs);
	if (readl(cam->regs + CAM_ID) != CAM_ID_VALUE)
		return dev_err_probe(dev, -ENODEV, "no Aurora camera block here\n");
	writel(0, cam->regs + CAM_CTRL);

	irq = platform_get_irq(pdev, 0);
	if (irq < 0)
		return irq;
	ret = devm_request_irq(dev, irq, aurora_cam_irq, 0, "aurora-cam", cam);
	if (ret)
		return ret;
	ret = of_reserved_mem_device_init(dev);
	if (ret)
		return dev_err_probe(dev, ret, "no memory-region\n");

	ret = v4l2_device_register(dev, &cam->v4l2);
	if (ret)
		return ret;
	q = &cam->queue;
	q->type = V4L2_BUF_TYPE_VIDEO_CAPTURE;
	q->io_modes = VB2_MMAP | VB2_READ | VB2_DMABUF;
	q->dev = dev;
	q->drv_priv = cam;
	q->buf_struct_size = sizeof(struct aurora_buf);
	q->ops = &cam_vb2_ops;
	q->mem_ops = &vb2_dma_contig_memops;
	q->timestamp_flags = V4L2_BUF_FLAG_TIMESTAMP_MONOTONIC;
	q->min_queued_buffers = 1;
	q->lock = &cam->lock;
	ret = vb2_queue_init(q);
	if (ret)
		goto unreg;

	strscpy(cam->vdev.name, "aurora-cam", sizeof(cam->vdev.name));
	cam->vdev.release = video_device_release_empty;
	cam->vdev.fops = &cam_fops;
	cam->vdev.ioctl_ops = &cam_ioctl_ops;
	cam->vdev.v4l2_dev = &cam->v4l2;
	cam->vdev.queue = q;
	cam->vdev.lock = &cam->lock;
	cam->vdev.device_caps = V4L2_CAP_VIDEO_CAPTURE | V4L2_CAP_STREAMING | V4L2_CAP_READWRITE;
	video_set_drvdata(&cam->vdev, cam);
	ret = video_register_device(&cam->vdev, VFL_TYPE_VIDEO, -1);
	if (ret)
		goto unreg;
	dev_info(dev, "%s: %ux%u RGB565\n", video_device_node_name(&cam->vdev), cam->width, cam->height);
	return 0;
unreg:
	v4l2_device_unregister(&cam->v4l2);
	return ret;
}

static const struct of_device_id aurora_cam_of_match[] = {
	{ .compatible = "aurora,g1-camera" },
	{ }
};

static struct platform_driver aurora_cam_driver = {
	.probe	= aurora_cam_probe,
	.driver	= {
		.name			= "aurora-cam",
		.of_match_table		= aurora_cam_of_match,
		.suppress_bind_attrs	= true,
	},
};
builtin_platform_driver(aurora_cam_driver);
