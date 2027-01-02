/* speech.c: turns sound into words, on this processor, without a connection. */
#ifndef SPEECH_H
#define SPEECH_H
#include <stddef.h>
#include <stdint.h>
#define SPEECH_RATE 16000			/* samples a second, one channel */
int speech_init(const void *file, size_t size);	/* 0, or -errno; the file stays in use */
int speech_wording(const void *file, size_t size);	/* the table of likely wording, if there is one */
int speech_open(void);				/* both, from /lib/speech.net and /lib/speech.lm */
/* Words that are more likely than others, such as the names of apps and contacts: each gets `gain`
 * (about 0.5 to 2) on top for every piece of it that is heard. Call before speech_start(). */
int speech_expect(const char *word, float gain);
void speech_forget(void);			/* drops all expected words */
void speech_start(void);			/* a new sentence begins */
void speech_feed(const int16_t *pcm, int n);	/* 320 ms at a time cause work, the rest waits */
int speech_text(char *out, size_t n);		/* the words so far, small letters; their number */
int speech_quiet_ms(void);			/* how long ago the last new word began */
void speech_end(void);				/* the sentence is over: works off what waits */
#endif
