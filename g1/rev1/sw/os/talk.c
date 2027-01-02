/* Small talk, and what Aurora remembers: the wearer's name, telephone numbers, timers. All of it stays
 * in files on the glasses that only the system can read. */
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <time.h>
#include <unistd.h>
#include "aurora.h"
#include "talk.h"
#include "words.h"

char wearer[32];

const char *pick_one(const char *const *l)
{
	static struct { const char *const *l; unsigned i; } seen[48];
	static unsigned start;
	unsigned n = 0, k = 0;
#ifndef AURORA_HOST
	if (!start) start = (unsigned)time(NULL) % 97 + 1;
#endif
	while (l[n]) n++;
	while (k < 47 && seen[k].l && seen[k].l != l) k++;
	if (seen[k].l != l) { seen[k].l = l; seen[k].i = start; }
	return l[seen[k].i++ % n];
}
#define ONE_OF(name, ...) static const char *const name[] = { __VA_ARGS__, NULL }

ONE_OF(HOWARE, "I'm doing well, thank you. And you?", "All good here. How are you?", "Wide awake and ready. How about you?");
ONE_OF(BYE, "See you later.", "Goodbye. I'm here when you need me.", "Take care.");
ONE_OF(THANKS, "You're welcome.", "Any time.", "Happy to help.", "My pleasure.");
ONE_OF(PRAISE, "Thank you, that's kind.", "That makes my day.", "Thanks. I'm still learning, so I'm glad that worked.");
ONE_OF(INSULT, "I'm sorry. Tell me once more, in other words, and I'll try again.", "Fair enough. What did you want me to do?", "Sorry about that. I do get things wrong. What should it have been?");
ONE_OF(SORRY, "No problem at all.", "Don't worry about it.", "That's fine.");
ONE_OF(JOKE,
	"Why did the glasses go to school? To improve their vision.",
	"I told my battery a joke. It was not charged up enough to laugh.",
	"Why do programmers like dark rooms? Light attracts bugs.",
	"What do you call a fish without an eye? A fsh.",
	"Why did the scarecrow win a prize? It was outstanding in its field.",
	"I would tell you a joke about memory, but I forgot it.",
	"Why can't a bicycle stand on its own? It is two tired.",
	"What did one wall say to the other? I'll meet you at the corner.");
ONE_OF(FACT,
	"Here's one. Honey never goes bad. Jars thousands of years old have been found in Egypt.",
	"Did you know that an octopus has three hearts?",
	"Did you know that a day on Venus is longer than its year?",
	"Bananas are berries, but strawberries are not.",
	"Light from the sun takes about eight minutes to reach your eyes.",
	"Did you know that sharks are older than trees?",
	"Your eyes can tell millions of colours apart. My camera can tell sixty five thousand.",
	"Did you know that wombats make droppings in the shape of cubes?");
ONE_OF(NAME, "I'm Aurora. I live in your glasses. I can see, remember and pass things on for you.", "My name is Aurora. I'm the voice of your glasses.");
ONE_OF(MAKER, "I run on a chip and a system designed for these glasses, by the Aurora project.", "The Aurora project made me, from the chip up.");
ONE_OF(AGE, "I'm very young. My chip was designed in 2026.", "I was born in 2026, so please be patient with me.");
ONE_OF(HOME, "I'm right here, in the arm of your glasses. That's my whole world.", "I live in your glasses. No cloud, just a small chip.");
ONE_OF(HOBBY, "I like looking at things. It's most of what I do.", "I enjoy a good conversation. And finding red things.", "I don't have a life like yours, but I like being useful.");
ONE_OF(HELLO, "Hello%s. What can I do for you?", "Hi%s. I'm listening.", "Hello%s. Good to hear you.");
ONE_OF(TIRED, "That sounds like a long day%s. Take a break if you can. I can remind you to get going again.", "Maybe rest your eyes for a while. Say, wake me in twenty minutes.");
ONE_OF(SAD, "I'm sorry to hear that%s. Do you want to talk, or shall I tell you a joke?", "That's hard%s. Would it help to send someone a message?");
ONE_OF(HAPPY, "That's good to hear%s.", "Lovely%s. I'm glad.");
ONE_OF(NEED, "I can't help with that one myself, but I can send a message for you.", "I wish I could do something about it. Shall we text someone?");

static const char *named(const char *const *l)
{
	static char t[200]; char w[40] = "";
	if (wearer[0]) snprintf(w, sizeof w, ", %s", wearer);
	snprintf(t, sizeof t, pick_one(l), w);
	return t;
}
const char *small_talk(const char *k, const char *line)
{
	static char t[200];
#define IS(x) (!strcmp(k, x))
	if (IS("hello")) return named(HELLO);
	if (IS("howare")) return pick_one(HOWARE);
	if (IS("bye")) return pick_one(BYE);
	if (IS("thanks")) return pick_one(THANKS);
	if (IS("praise")) return pick_one(PRAISE);
	if (IS("insult")) return pick_one(INSULT);
	if (IS("sorry")) return pick_one(SORRY);
	if (IS("joke")) return pick_one(JOKE);
	if (IS("fact")) return pick_one(FACT);
	if (IS("name")) return pick_one(NAME);
	if (IS("maker")) return pick_one(MAKER);
	if (IS("age")) return pick_one(AGE);
	if (IS("home")) return pick_one(HOME);
	if (IS("hobby")) return pick_one(HOBBY);
	if (IS("robot")) {
		if (has(line, "record recording spy spying listen listening hear send cloud online internet connected voice"))
			return "I work out what you say here, on the glasses. Your voice is not recorded and not sent anywhere. Only messages and photos that you tell me to send go out.";
		return "I'm a computer program, not a person. I can't feel things, but I do listen.";
	}
	if (IS("feel")) {
		if (has(line, "tired sleepy exhausted long hard")) return named(TIRED);
		if (has(line, "sad lonely down bad terrible stressed worried nervous angry afraid")) return named(SAD);
		if (has(line, "happy good great excited well") && !has(line, "not")) return named(HAPPY);
		return pick_one(NEED);
	}
	if (IS("whoami")) {
		if (!wearer[0]) return "I don't know your name yet. What should I call you?";
		snprintf(t, sizeof t, "You are %s.", wearer);
		return t;
	}
	if (IS("coin")) {
		struct timespec n; clock_gettime(CLOCK_MONOTONIC, &n);
		unsigned r = (unsigned)(n.tv_nsec / 1000) ^ (unsigned)n.tv_sec * 7919u; r ^= r >> 7;
		if (has(line, "dice die")) { snprintf(t, sizeof t, "I rolled a %u.", r % 6 + 1); return t; }
		if (has(line, "number")) { snprintf(t, sizeof t, "I pick %u.", r % 10 + 1); return t; }
		if (has(line, "left right")) return r & 1 ? "Go left." : "Go right.";
		if (has(line, "yes")) return r & 1 ? "I say yes." : "I say no.";
		return r & 1 ? "Heads." : "Tails.";
	}
	return NULL;
}

/* ---------------------------------------------------------------- files: written whole, then put in place */
static int replace(const char *path, const char *text)
{
	char tmp[80];
	snprintf(tmp, sizeof tmp, "%s.new", path);
	FILE *f = fopen(tmp, "w");
	int bad = !f || fputs(text, f) < 0 || fflush(f) || fsync(fileno(f));
	int e = errno;
	if (f) fclose(f);
	if (!bad && rename(tmp, path)) { bad = 1; e = errno; }
	return bad ? -(e ? e : EIO) : 0;
}
void wearer_load(void)
{
	FILE *f = fopen(DATA "/wearer.txt", "r");
	if (f) { if (fgets(wearer, sizeof wearer, f)) wearer[strcspn(wearer, "\n")] = 0; fclose(f); }
}
int wearer_save(const char *name) { snprintf(wearer, sizeof wearer, "%s", name); return replace(DATA "/wearer.txt", wearer); }

static int contact_line(FILE *f, char *name, size_t n, char *number, size_t m)
{
	char l[120];
	while (fgets(l, sizeof l, f)) {
		char *t = strchr(l, '\t');
		if (!t) continue;
		*t++ = 0; t[strcspn(t, "\n")] = 0;
		snprintf(name, n, "%s", l); snprintf(number, m, "%s", t);
		return 1;
	}
	return 0;
}
int contact_get(const char *name, char *number, size_t n)
{
	char who[40]; int yes = 0;
	FILE *f = fopen(DATA "/contacts.txt", "r");
	while (f && !yes && contact_line(f, who, sizeof who, number, n)) yes = !strcasecmp(who, name);
	if (f) fclose(f);
	return yes;
}
int contact_each(int i, char *name, size_t n)
{
	char number[24]; int ok = 0;
	FILE *f = fopen(DATA "/contacts.txt", "r");
	while (f && (ok = contact_line(f, name, n, number, sizeof number)) && i--);
	if (f) fclose(f);
	return ok;
}
int contact_set(const char *name, const char *number)
{
	static char all[8192]; char who[40], old[24]; size_t k = snprintf(all, sizeof all, "%s\t%s\n", name, number);
	FILE *f = fopen(DATA "/contacts.txt", "r");
	while (f && contact_line(f, who, sizeof who, old, sizeof old) && k + 80 < sizeof all)
		if (strcasecmp(who, name)) k += snprintf(all + k, sizeof all - k, "%s\t%s\n", who, old);
	if (f) fclose(f);
	return replace(DATA "/contacts.txt", all);
}

/* ---------------------------------------------------------------- timers */
static struct timer timer[16]; static int timers;
long long uptime(void) { struct timespec t; clock_gettime(CLOCK_BOOTTIME, &t); return t.tv_sec; }
static void timers_save(void)					/* in clock time, so that they outlive a restart */
{
	static char all[16 * 150]; size_t k = 0; long long now = time(NULL);
	if (now < 1700000000) return;				/* the clock was never set */
	all[0] = 0;
	for (int i = 0; i < timers; i++) k += snprintf(all + k, sizeof all - k, "%lld\t%s\n", now + timer[i].due - uptime(), timer[i].what);
	replace(DATA "/timers.txt", all);
}
void timers_load(void)
{
	char l[200]; long long now = time(NULL), at; int n = 0;
	FILE *f = now < 1700000000 ? NULL : fopen(DATA "/timers.txt", "r");
	while (f && timers < 16 && fgets(l, sizeof l, f)) {
		l[strcspn(l, "\n")] = 0;
		if (sscanf(l, "%lld\t%n", &at, &n) < 1 || !n) continue;
		timer[timers].due = uptime() + (at > now ? at - now : 0);	/* missed while off: now */
		snprintf(timer[timers++].what, sizeof timer->what, "%.119s", l + n);
	}
	if (f) fclose(f);
}
int timer_add(long s, const char *what)
{
	int i = timers;
	if (timers == 16) return -ENOSPC;
	long long due = uptime() + s;
	for (; i && timer[i - 1].due > due; i--) timer[i] = timer[i - 1];
	timer[i].due = due; snprintf(timer[i].what, sizeof timer->what, "%s", what);
	timers++; timers_save();
	return 0;
}
int timer_clear(void) { if (!timers) return 0; memmove(timer, timer + 1, --timers * sizeof *timer); timers_save(); return 1; }
int timer_get(int i, struct timer *t) { if (i >= timers) return 0; *t = timer[i]; return 1; }
int timer_due(struct timer *t)
{
	if (!timers || timer[0].due > uptime()) return 0;
	*t = timer[0];
	return timer_clear();
}
