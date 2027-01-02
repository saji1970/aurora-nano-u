/* Aurora listens and speaks. Recognition (speech.c) and the voice (Flite, from Carnegie Mellon
 * University) both run on this processor; nothing that is said leaves it.
 *
 * Two threads work beside the conversation: one listens and finds out where a sentence begins and ends,
 * one speaks. In the emulator the browser page "talk" is microphone, speaker and display (see
 * sw/emulator/talk.py), over a TCP connection: one letter, four bytes of length, then the content.
 * On the chip the microphone and speaker still need a driver; until then voice_open() says so. */
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <time.h>
#include <unistd.h>
#include "aurora.h"
#include "speech.h"
#include "voice.h"
#include "words.h"

#ifndef AURORA_VOICE
int voice_open(void) { return -ENODEV; }
int voice_event(struct voice_event *e) { (void)e; return 0; }
void voice_say(const char *t) { (void)t; }
void voice_hush(void) { }
int voice_speaking(void) { return 0; }
void voice_style(int l, int s) { (void)l; (void)s; }
void voice_state(const char *w) { (void)w; }
void voice_line(int k, const char *t) { (void)k; (void)t; }
void voice_picture(const uint16_t *p, int w, int h) { (void)p; (void)w; (void)h; }
#else
#include <flite.h>
cst_voice *AURORA_VOICE(const char *dir);

static int ev[2] = { -1, -1 };
static volatile int peer = -1, speaking, hush, loud, slow, mode;	/* mode: 0 deaf, 1 one sentence, 2 always on */
static pthread_mutex_t out_lock = PTHREAD_MUTEX_INITIALIZER, say_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t say_more = PTHREAD_COND_INITIALIZER;
static char queue[2048];

static int all(int s, const void *p, size_t n) { for (const char *c = p; n; ) { ssize_t r = send(s, c, n, MSG_NOSIGNAL); if (r <= 0) return -1; c += r; n -= r; } return 0; }
static void put(char kind, const void *p, uint32_t n)
{
	char h[5] = { kind, n, n >> 8, n >> 16, n >> 24 };
	pthread_mutex_lock(&out_lock);
	if (peer >= 0 && (all(peer, h, 5) || all(peer, p, n))) shutdown(peer, SHUT_RDWR);
	pthread_mutex_unlock(&out_lock);
}
static void post(enum voice_kind k, int open, const char *t)
{
	struct voice_event e = { .kind = k, .open = open };
	snprintf(e.text, sizeof e.text, "%s", t);
	if (write(ev[1], &e, sizeof e) < 0) {}			/* smaller than PIPE_BUF: in one piece */
}
int voice_event(struct voice_event *e) { return read(ev[0], e, sizeof *e) == sizeof *e; }
void voice_state(const char *w) { put('H', w, strlen(w)); }
void voice_line(int k, const char *t) { put(k, t, strlen(t)); }
void voice_picture(const uint16_t *p, int w, int h) { put('F', p, w * h * 2); }
void voice_style(int l, int s) { loud = l; slow = s; }
int voice_speaking(void) { return speaking; }

/* ------------------------------------------------------------ speaking */
static void *speaker(void *v)
{
	(void)v;
	flite_init();
	cst_voice *voice = AURORA_VOICE(NULL);
	for (;;) {
		char t[2048];
		pthread_mutex_lock(&say_lock);
		while (!queue[0]) pthread_cond_wait(&say_more, &say_lock);
		strcpy(t, queue); queue[0] = 0; hush = 0;
		pthread_mutex_unlock(&say_lock);
		for (char *p = t; *p && !hush; ) {		/* sentence by sentence: the first is heard sooner */
			size_t n = 0;
			while (p[n] && !(strchr(".!?", p[n]) && (p[n + 1] == ' ' || !p[n + 1]))) n++;
			if (p[n]) n++;
			char was = p[n]; p[n] = 0;
			feat_set_float(voice->features, "duration_stretch", 1 + .2f * slow);
			cst_wave *w = flite_text_to_wave(p, voice);
			p[n] = was; p += n; while (*p == ' ') p++;
			if (!w) continue;
			float g = powf(1.5f, loud);
			for (int i = 0; i < w->num_samples; i++) { float s = w->samples[i] * g; w->samples[i] = s > 32767 ? 32767 : s < -32767 ? -32767 : s; }
			if (!hush) put('S', w->samples, w->num_samples * 2);
			delete_wave(w);
		}
		put('D', "", 0);				/* the page answers Q when it has played all */
	}
	return NULL;
}
void voice_say(const char *t)
{
	if (peer < 0 || !*t) return;
	pthread_mutex_lock(&say_lock);
	size_t n = strlen(queue);
	snprintf(queue + n, sizeof queue - n, "%s%s", n ? " " : "", t);
	speaking = 1;
	pthread_cond_signal(&say_more);
	pthread_mutex_unlock(&say_lock);
}
void voice_hush(void)
{
	pthread_mutex_lock(&say_lock);
	queue[0] = 0; hush = 1; speaking = 0;
	pthread_mutex_unlock(&say_lock);
	put('X', "", 0);
}

/* ------------------------------------------------------------ listening */
#define STEP	320				/* 20 ms */
#define BEFORE	20				/* 400 ms from before the voice was noticed */
static float noise = 200;
static int talking, still, waited, loud_steps;
static int16_t past[BEFORE][STEP]; static int at_past;
static char last[256];

static void reset(void) { talking = still = waited = loud_steps = 0; last[0] = 0; }
/* A sentence that stops at such a word goes on. */
static int unfinished(const char *t)
{
	const char *w = strrchr(t, ' '); w = w ? w + 1 : t;
	return has(w, "and to the a my that text tell message ask send in at for with is of remind aurora saying your because but or");
}
static void finish(void)
{
	char t[256];
	voice_state("thinking");
	speech_end(); speech_text(t, sizeof t);
	int one = mode == 1;
	if (one) mode = 0;
	reset();
	if (*t) post(VOICE_HEARD, !one, t); else voice_state(one ? "I heard nothing" : "listening");
}
static void step(const int16_t *pcm)
{
	float e = 0;
	for (int i = 0; i < STEP; i++) e += (float)pcm[i] * pcm[i];
	e = sqrtf(e / STEP);
	int voice = e > noise * 3 + 60;
	if (!talking) noise += (e - noise) * (e < noise ? .2f : .01f);
	if (noise < 20) noise = 20;
	if (!talking) {
		memcpy(past[at_past++ % BEFORE], pcm, sizeof *past);
		loud_steps = voice ? loud_steps + 1 : 0;
		if (loud_steps >= 4) {
			talking = 1; still = 0;
			speech_start();
			for (int i = at_past < BEFORE ? 0 : at_past - BEFORE; i < at_past; i++) speech_feed(past[i % BEFORE], STEP);
			at_past = 0;
			voice_state("listening");
		} else if (mode == 1 && ++waited > 400) { mode = 0; reset(); voice_state("I heard nothing"); }
		return;
	}
	char t[256];
	speech_feed(pcm, STEP);
	still = voice ? 0 : still + 1;
	waited++;
	int words = speech_text(t, sizeof t);
	if (strcmp(t, last)) { strcpy(last, t); post(VOICE_PARTIAL, mode == 2, t); }
	if (!words && still > 60) { int one = mode == 1; reset(); if (one) voice_state("listening"); return; }
	if (words && still >= (unfinished(t) ? 80 : 35) && speech_quiet_ms() > 300) finish();
	else if (talking && waited > 1000) finish();		/* 20 seconds are enough */
}
/* an app from the developer's computer: "folder/file", a zero, and what is in it. Emulator only. */
static void app_file(const char *p, size_t n)
{
	char path[160]; size_t k = strnlen(p, n); const char *slash = memchr(p, '/', k);
	if (k == n || k > 100 || !slash || slash == p || slash[1] == 0 || memchr(slash + 1, '/', k - (slash + 1 - p)) ||
	    strspn(p, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-/") != k || p[0] == '.' || slash[1] == '.') return;
	mkdir("/tmp/apps", 0755); chmod("/tmp/apps", 0755);	/* past the umask: the app is another user */
	snprintf(path, sizeof path, "/tmp/apps/%.*s", (int)(slash - p), p); mkdir(path, 0755); chmod(path, 0755);
	snprintf(path, sizeof path, "/tmp/apps/%s", p);
	int f = open(path, O_WRONLY | O_CREAT | O_TRUNC, 0755);
	if (f < 0) return;
	if (write(f, p + k + 1, n - k - 1) < 0) perror(path);
	fchmod(f, 0755); close(f);
}
static int get(int s, void *p, size_t n) { for (char *c = p; n; ) { ssize_t r = recv(s, c, n, 0); if (r <= 0) return -1; c += r; n -= r; } return 0; }
static void *listener(void *v)
{
	const char *where = getenv("AURORA_TALK");
	struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(18474) };
	static char in[1 << 20]; static int16_t rest[STEP]; int nrest = 0; (void)v;

	inet_pton(AF_INET, where ? where : "10.0.2.2", &a.sin_addr);
	for (;;) {
		int s = socket(AF_INET, SOCK_STREAM | SOCK_CLOEXEC, 0); uint8_t h[5];
		if (s < 0 || connect(s, (struct sockaddr *)&a, sizeof a)) { if (s >= 0) close(s); sleep(1); continue; }
		peer = s;
		post(VOICE_LINK, 1, "");
		while (!get(s, h, 5)) {
			uint32_t n = h[1] | h[2] << 8 | h[3] << 16 | (uint32_t)h[4] << 24;
			if (n >= sizeof in || get(s, in, n)) break;
			in[n] = 0;
			switch (h[0]) {
			case 'A':				/* sound from the microphone */
				if (!mode || speaking) { nrest = 0; break; }	/* it would hear itself */
				for (uint32_t i = 0; i + 1 < n; i += 2) { memcpy(&rest[nrest++], in + i, 2); if (nrest == STEP) { nrest = 0; if (mode) step(rest); } }
				break;
			case 'M': mode = in[0] - '0'; reset(); at_past = 0; if (mode == 1) voice_hush(); voice_state(mode ? "listening" : ""); break;
			case 'E': if (talking) finish(); else { mode = 0; reset(); voice_state(""); } break;
			case 'T': post(VOICE_TYPED, 0, in); break;
			case 'Q': if (!queue[0]) speaking = 0; break;
			case 'I': app_file(in, n); break;
			case 'L': post(VOICE_APPS, 0, ""); break;
			}
		}
		mode = speaking = 0; reset();
		pthread_mutex_lock(&out_lock); peer = -1; close(s); pthread_mutex_unlock(&out_lock);
		post(VOICE_LINK, 0, "");
	}
	return NULL;
}
int voice_open(void)
{
	pthread_t t; int e;
	if ((e = speech_open())) return e;
	if (pipe2(ev, O_CLOEXEC)) return -errno;
	fcntl(ev[0], F_SETFL, O_NONBLOCK);
	if (pthread_create(&t, NULL, speaker, NULL) || pthread_create(&t, NULL, listener, NULL)) return -EAGAIN;
	return ev[0];
}
#endif
