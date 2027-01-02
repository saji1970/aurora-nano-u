/* lang.c: the language model that finds out what the wearer wants. */
#ifndef LANG_H
#define LANG_H
#include <stddef.h>
#include <stdint.h>
struct lang_word { const char *from, *to; int len; };
struct lang {
	char intent[9];			/* "photo", "note", ... or "none" */
	float sure;			/* 0 to 1 */
	float sense[128];		/* what the sentence is about: sentences that mean the same point the same way */
	int words;			/* how many it read */
	const char *from, *to;		/* the message or note in the line, if the intent has one */
};
int lang_init(const void *file, size_t size);	/* 0, or -errno */
int lang_open(void);				/* the same with /lib/lang.net */
int lang_read(const char *line, struct lang *r);
#endif
