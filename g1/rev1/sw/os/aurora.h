/* Aurora OS for the Aurora G1 rev 1: shared declarations. */
#ifndef AURORA_H
#define AURORA_H
#include <stddef.h>
#include <stdint.h>

#ifndef DATA
#define DATA "/data"				/* what the wearer keeps: notes, photos, contacts */
#endif

/* camera.c: one RGB565 frame from /dev/video0 */
#define CAM_W 320
#define CAM_H 240
int camera_grab(uint16_t *px);			/* 0, or -errno */

/* image.c: a JPEG file from an RGB565 picture; its length, or -errno */
int image_jpeg(const uint16_t *px, int w, int h, int quality, void *out, size_t room);

/* npu.c: find the largest patch of a colour in a camera frame */
struct box { int x0, y0, x1, y1; };
#define MAX_BOX 6
int npu_find_colour(const uint16_t *px, const char *colour, struct box *b);	/* 1 found, 0 not, -errno */
int npu_colour_known(const char *word);
struct aurora_npu_job;
int npu_open(void);			/* a descriptor, or -errno */
int npu_run(int fd, struct aurora_npu_job *job);
void npu_close(int fd);
int npu_selftest(void);				/* wrong results, or -errno */

/* pins.c: buttons, and the motion sensor on the I2C bus */
int buttons_open(void);				/* a descriptor, or -1 */
const char *button_line(int fd, int asked);	/* the line a press stands for, or NULL */
int motion_sensor(void);			/* 0 = answers, or -errno */

/* person.c: the person detector on the NPU2 */
struct person {
	struct box at[MAX_BOX];			/* where, largest first; people close together share one */
	int best, threshold;			/* highest score, and what counts as a person */
	unsigned clocks;			/* of the engine */
};
int person_in_view(const uint16_t *px, struct person *p);	/* number of places with people, -errno */

/* modem.c: the 5G modem on /dev/ttyS1 */
struct modem_info { int registered; int bars; char oper[32]; };
int modem_open(void);				/* 0, or -errno */
int modem_info(struct modem_info *m);
int modem_time(char *out, size_t n);		/* network time, "2026-12-24 18:30" */
int modem_sms(const char *number, const char *text);
int modem_data(const char *apn);		/* open the mobile data link */

/* net.c: mobile data and the command centre */
int net_address(char *out, size_t n);		/* 0, or -errno while there is no link */
int centre_post(const char *path, const char *type, const void *body, size_t len, char *reply, size_t rn);

/* hud.c: the see-through display. Black is transparent on the glasses. */
struct hud {
	char left[40], right[40];		/* top line */
	const uint16_t *photo;			/* CAM_W x CAM_H, or NULL */
	int boxes; struct box box[MAX_BOX]; char tag[24];
	char you[80];				/* what the wearer said */
	char say[8][64]; int lines;		/* the answer */
};
int hud_open(void);
void hud_draw(const struct hud *h);
#endif
