/* voice.c: Aurora listens and speaks. Without a microphone and a speaker everything stays typed. */
#ifndef VOICE_H
#define VOICE_H
#include <stdint.h>
enum voice_kind { VOICE_HEARD, VOICE_PARTIAL, VOICE_TYPED, VOICE_APPS, VOICE_LINK };
struct voice_event { enum voice_kind kind; int open; char text[256]; };
/* open: 1 = heard with the microphone always on, so it may not be meant for Aurora */

int voice_open(void);				/* a descriptor that is readable when there is an event */
int voice_event(struct voice_event *e);		/* 1 = got one */
void voice_say(const char *text);		/* speaks it after what is already waiting */
void voice_hush(void);				/* stops speaking */
int voice_speaking(void);
void voice_style(int loud, int slow);		/* each -2 .. 2, 0 is normal */
void voice_state(const char *what);		/* "listening", "thinking", "you said: ..." for the glasses' stand-in */
void voice_line(int who, const char *text);	/* who: 'Y' the wearer, 'R' Aurora; what was said, for the same */
void voice_picture(const uint16_t *px, int w, int h);	/* what the display shows, for the same */
#endif
