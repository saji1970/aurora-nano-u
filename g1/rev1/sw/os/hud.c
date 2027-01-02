/* Heads-up display on /dev/fb0 (640 wide, 400 to 480 high; RGB565, or XRGB8888 in the emulator), drawn in ordinary memory and
 * copied to the hidden buffer, which is then shown at the next frame. */
#include <errno.h>
#include <fcntl.h>
#include <linux/fb.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include "aurora.h"
#include "font.h"
#include "voice.h"

#define W 640
#define H 480
static uint16_t s[H][W] __attribute__((aligned(8)));
static uint8_t *fb;
static int fd = -1, page;
static struct fb_var_screeninfo var;
static unsigned stride;

#define RGB(r, g, b) ((uint16_t)((r) >> 3 << 11 | (g) >> 2 << 5 | (b) >> 3))
#define CYAN   RGB(90, 225, 235)
#define WHITE  RGB(235, 240, 245)
#define GREY   RGB(130, 145, 155)
#define AMBER  RGB(255, 190, 60)

int hud_open(void)
{
	struct fb_fix_screeninfo fix;

	fd = open("/dev/fb0", O_RDWR);
	if (fd < 0)
		return -errno;
	if (ioctl(fd, FBIOGET_VSCREENINFO, &var) || ioctl(fd, FBIOGET_FSCREENINFO, &fix))
		return -errno;
	if (var.xres != W || var.yres < 400 || var.yres > H || (var.bits_per_pixel != 16 && var.bits_per_pixel != 32))
		return -EINVAL;
	stride = fix.line_length;
	fb = mmap(NULL, fix.smem_len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
	if (fb == MAP_FAILED) { fb = NULL; return -errno; }
	return 0;
}

static void rect(int x, int y, int w, int h, uint16_t c)
{
	for (int j = y; j < y + h; j++)
		for (int i = x; i < x + w; i++)
			if (i >= 0 && i < W && j >= 0 && j < H) s[j][i] = c;
}
static void frame(int x, int y, int w, int h, int t, uint16_t c)
{
	rect(x, y, w, t, c); rect(x, y + h - t, w, t, c); rect(x, y, t, h, c); rect(x + w - t, y, t, h, c);
}
static int text_w(const struct font *f, const char *t)
{
	int w = 0;
	for (; *t; t++) if (*t >= 32 && *t < 127) w += f->w[*t - 32];
	return w;
}
/* scales the colour by the glyph's coverage: the background is black */
static int text(const struct font *f, int x, int y, const char *t, uint16_t c)
{
	for (; *t; t++) {
		if (*t < 32 || *t >= 127) continue;
		int w = f->w[*t - 32];
		const uint8_t *p = f->px + f->off[*t - 32];
		if (x + w > W) break;
		for (int j = 0; j < f->h; j++)
			for (int i = 0; i < w; i++) {
				unsigned a = p[j * w + i];
				if (a) s[y + j][x + i] = (((c >> 11) * a + 127) / 255) << 11 | (((c >> 5 & 63) * a + 127) / 255) << 5 | ((c & 31) * a + 127) / 255;
			}
		x += w;
	}
	return x;
}

void hud_draw(const struct hud *h)
{
	memset(s, 0, sizeof s);
	text(&font_big, 20, 14, h->left, CYAN);
	text(&font_small, W - 20 - text_w(&font_small, h->right), 19, h->right, WHITE);
	rect(20, 46, W - 40, 1, GREY);

	int tx = 20, ty = 70, vh = fb ? (int)var.yres : H, foot = vh - 56;	/* the lower line and what the wearer said */
	if (h->photo) {
		for (int y = 0; y < CAM_H; y++) memcpy(&s[66 + y][20], h->photo + y * CAM_W, CAM_W * 2);
		frame(18, 64, CAM_W + 4, CAM_H + 4, 2, CYAN);
		for (const struct box *b = h->box; b < h->box + h->boxes; b++) {
			frame(20 + b->x0, 66 + b->y0, b->x1 - b->x0 + 1, b->y1 - b->y0 + 1, 3, AMBER);
			text(&font_small, 20 + b->x0, 66 + b->y0 - 20 < 66 ? 66 + b->y1 + 4 : 66 + b->y0 - 20, h->tag, AMBER);
		}
		tx = 362;
	}
	for (int i = 0; i < h->lines && ty + i * 24 + 20 < foot; i++) text(&font_small, tx, ty + i * 24, h->say[i], WHITE);

	rect(20, foot, W - 40, 1, GREY);
	if (h->you[0]) {
		int x = text(&font_small, 20, foot + 14, "You: ", CYAN);
		text(&font_small, x, foot + 14, h->you, WHITE);
	}

	voice_picture(&s[0][0], W, vh);
	if (!fb)
		return;
	if (var.yres_virtual >= 2 * var.yres) page ^= 1;		/* else there is only one buffer */
	uint8_t *d = fb + page * vh * stride;
	for (int y = 0; y < vh; y++)
		if (var.bits_per_pixel == 16) memcpy(d + y * stride, s[y], W * 2);
		else for (int x = 0; x < W; x++) {
			unsigned p = s[y][x], r = p >> 11, g = p >> 5 & 63, b = p & 31;
			((uint32_t *)(d + y * stride))[x] = (r << 3 | r >> 2) << 16 | (g << 2 | g >> 4) << 8 | (b << 3 | b >> 2);
		}
	var.yoffset = page * vh;
	ioctl(fd, FBIOPAN_DISPLAY, &var);
	int zero = 0;
	ioctl(fd, FBIO_WAITFORVSYNC, &zero);		/* the old buffer is free after this */
}
