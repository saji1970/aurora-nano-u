/* apps.c: other people's apps take part in the conversation. See docs/app-conversation.md. */
#ifndef APPS_H
#define APPS_H
#include <stddef.h>
#include "lang.h"
enum app_risk { APP_READ, APP_ACT, APP_SENSITIVE };
struct app_param { char name[24], ask[100]; int number, needed; char choice[12][24]; int choices; char value[160]; };
struct app_can {
	char id[24], title[64], confirm[120];
	enum app_risk risk;
	struct app_param param[6]; int params;
	struct { char say[80]; float sense[128]; } example[12]; int examples;
};
struct app { char name[32], id[64], dir[120]; int uid; struct app_can can[8]; int cans; };
struct app_pick { struct app *app; struct app_can *can; float sure; int exact; };

int apps_load(void);				/* how many; call again after apps were added */
struct app *app_number(int i);			/* NULL after the last */
void apps_expect(void);				/* tells the speech recogniser their words */
/* The app action that fits the line best, its blanks filled in as far as the line has them. 0 = none. */
int apps_match(const char *line, const struct lang *l, struct app_pick *p);
struct app_param *app_missing(struct app_can *c);	/* the next blank to ask for, or NULL */
int app_fill(struct app_param *p, const char *line);	/* takes an answer; 0 = does not fit */
void app_question(const struct app_can *c, char *out, size_t n);	/* what to confirm */

/* One running app. Each call returns when the app asks something (1), has finished (0), or failed (-errno). */
typedef void app_say(const char *text, int aloud);
int app_start(struct app *a, struct app_can *c, app_say *say);
int app_answer(const char *line, int yes_no);	/* yes_no: 1, 0, or -1 for neither */
void app_stop(void);
#endif
