/* talk.c: what Aurora says when it is just talking, and what it remembers about the wearer. */
#ifndef TALK_H
#define TALK_H
#include <stddef.h>
const char *small_talk(const char *intent, const char *line);	/* an answer, or NULL if the intent is none of these */
const char *pick_one(const char *const *list);			/* another one each time; the list ends with NULL */
extern char wearer[32];						/* their name, or "" */
void wearer_load(void);
int wearer_save(const char *name);
int contact_get(const char *name, char *number, size_t n);	/* 1 = known */
int contact_set(const char *name, const char *number);		/* 0, or -errno */
int contact_each(int i, char *name, size_t n);			/* 0 after the last */
struct timer { long long due; char what[120]; };		/* in seconds since the glasses were switched on */
long long uptime(void);
int timer_add(long seconds, const char *what);			/* 0, or -ENOSPC */
int timer_due(struct timer *t);					/* 1 = this one is over; it is gone from the list */
int timer_get(int i, struct timer *t);				/* soonest first; 0 after the last */
int timer_clear(void);						/* drops the soonest; 0 if there was none */
void timers_load(void);
#endif
