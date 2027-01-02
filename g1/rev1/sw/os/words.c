/* Small tools for spoken and typed sentences. */
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include "words.h"

static size_t wlen(const char *p) { return strcspn(p, " "); }
static const char *next(const char *p) { p += wlen(p); return p + strspn(p, " "); }
static int is(const char *p, const char *w)
{
	size_t n = strlen(w), k = wlen(p);
	while (k && strchr(",.!?;:", p[k - 1])) k--;
	return k == n && !strncasecmp(p, w, n);
}
static int any(const char *p, const char *list)
{
	char w[24];
	for (const char *q = list; *q; q = next(q)) { snprintf(w, sizeof w, "%.*s", (int)wlen(q), q); if (is(p, w)) return 1; }
	return 0;
}
int word_count(const char *l) { int n = 0; for (l += strspn(l, " "); *l; l = next(l)) n++; return n; }
const char *skip_words(const char *l, int n) { while (n-- && *l) l = next(l); return l; }
int has(const char *line, const char *words)
{
	for (const char *q = words; *q; q = next(q))
		for (const char *p = line; *p; p = next(p)) {	/* an underscore in the list stands for a space */
			const char *a = q, *b = p;
			while (*a && *a != ' ' && (tolower((unsigned char)*b) == *a || (*a == '_' && *b == ' '))) a++, b++;
			if ((!*a || *a == ' ') && !isalnum((unsigned char)*b) && (*b != '\'' || !isalpha((unsigned char)b[1]))) return 1;
		}
	return 0;
}

static const char *const ONES[] = { "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
	"twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen" };
static const char *const TENS[] = { "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety" };
static int one(const char *p) { for (int i = 0; i < 20; i++) if (is(p, ONES[i])) return i; return -1; }
int a_number(const char **p)
{
	const char *q = *p;
	int v;

	if (isdigit((unsigned char)*q)) { v = atoi(q); *p = next(q); return v; }
	if (is(q, "a") && (is(next(q), "few") || is(next(q), "couple"))) {
		v = is(next(q), "few") ? 3 : 2; q = next(next(q)); if (is(q, "of")) q = next(q);
		*p = q; return v;
	}
	if (is(q, "a") || is(q, "an")) { *p = next(q); return 1; }
	if ((v = one(q)) >= 0) { *p = next(q); return v; }
	for (int i = 0; i < 8; i++) if (is(q, TENS[i])) {
		v = 20 + 10 * i; q = next(q);
		int k = one(q);
		if (k > 0 && k < 10) { v += k; q = next(q); }
		*p = q; return v;
	}
	return -1;
}

/* one spoken digit, or several written ones, into out; how many words it took */
static int digits(const char *p, char *out, size_t *k, size_t n)
{
	int times = is(p, "double") ? 2 : is(p, "triple") ? 3 : 1, used = times > 1, d;
	if (used) p = next(p);
	size_t w = wlen(p), m = 0;
	if (!*p) return 0;
	while (m < w && (isdigit((unsigned char)p[m]) || (m && p[m] == '-') || (!m && p[m] == '+' && !*k))) m++;
	if (m && m == w && (w > 1 || p[0] != '+')) {
		for (int t = 0; t < times; t++) for (size_t i = 0; i < w; i++) if (p[i] != '-' && *k + 1 < n) out[(*k)++] = p[i];
		return used + 1;
	}
	if (is(p, "oh") || is(p, "o")) d = 0; else d = one(p);
	if (d < 0 || d > 9) return 0;
	while (times--) if (*k + 1 < n) out[(*k)++] = '0' + d;
	return used + 1;
}
int tidy(const char *in, char *out, size_t n)
{
	char l[256]; size_t k = 0; int called = 0;

	for (; *in && k + 1 < sizeof l; in++) {
		char c = (unsigned char)*in < 32 ? ' ' : *in;
		if (c == ' ' && (!k || l[k - 1] == ' ')) continue;
		l[k++] = c;
	}
	while (k && strchr(" .!?,;", l[k - 1])) k--;
	l[k] = 0;
	const char *p = l;
	for (;;) {
		if (any(p, "um uh erm hmm er") && *next(p)) p = next(p);
		else if (is(p, "aurora") || is(p, "arora")) { called = 1; p = next(p); }
		else if (any(p, "hey hi ok okay hello yo") && (is(next(p), "aurora") || is(next(p), "arora"))) {
			called = 1;
			if (*next(next(p))) p = next(next(p)); else { snprintf(out, n, "hello"); return 1; }	/* "hey aurora" and nothing else */
		} else break;
	}
	if (called && !*p) p = "hello";
	*out = 0;
	for (k = 0; *p; ) {
		char d[24]; size_t nd = 0; int words = 0, w; const char *q = p;
		while ((w = digits(q, d, &nd, sizeof d))) { words += w; q = skip_words(q, w); }
		if (words > 1 && nd >= 3 && (words >= 3 || nd >= 6)) {		/* "one two" stays as it is */
			k += snprintf(out + k, n - k, "%s%.*s", k ? " " : "", (int)nd, d); p = q;
		} else { k += snprintf(out + k, n - k, "%s%.*s", k ? " " : "", (int)wlen(p), p); p = next(p); }
		if (k >= n) break;
	}
	return called;
}

/* ---------------------------------------------------------------- time */
static long unit(const char *p)
{
	return any(p, "second seconds sec secs") ? 1 : any(p, "minute minutes min mins") ? 60 : any(p, "hour hours") ? 3600 : 0;
}
static const char *ending(const char *p, const char *line)	/* the end of the word before p */
{
	while (p > line && p[-1] == ' ') p--;
	return p;
}
static long duration(const char **p)
{
	const char *q = *p; long s = 0;

	if (is(q, "half") && any(next(q), "an a")) { q = next(next(q)); long u = unit(q); if (!u) return 0; *p = next(q); return u / 2; }
	for (int part = 0; part < 3; part++) {
		const char *r = q; double v;
		if (part && is(r, "and")) r = next(r);
		if (part && is(r, "a") && is(next(r), "half")) break;
		if ((v = a_number(&r)) < 0) break;
		if (is(r, "and") && is(next(r), "a") && is(next(next(r)), "half")) { v += .5; r = skip_words(r, 3); }
		long u = unit(r);
		if (!u) break;
		r = next(r);
		if (is(r, "and") && is(next(r), "a") && is(next(next(r)), "half")) { v += .5; r = skip_words(r, 3); }
		s += (long)(v * u); q = r;
	}
	if (s) *p = q;
	return s;
}
/* minutes since midnight, 0 to 719 if the half of the day is open (*open = 1) */
static int clock_time(const char **p, int *open)
{
	const char *q = *p; int h, m = 0;

	*open = 1;
	if (is(q, "noon") || is(q, "midday")) { *p = next(q); *open = 0; return 720; }
	if (is(q, "midnight")) { *p = next(q); *open = 0; return 0; }
	if (isdigit((unsigned char)*q)) {
		char *e; h = strtol(q, &e, 10);
		if (*e == ':') m = strtol(e + 1, &e, 10);
		if (!strncasecmp(e, "pm", 2) || !strncasecmp(e, "am", 2)) { *open = 0; h = h % 12 + (tolower((unsigned char)*e) == 'p') * 12; }
		if (h > 99 && h < 2400) { m = h % 100; h /= 100; }
		q = next(q);
	} else {
		int past = 0; const char *r = q;
		if (is(r, "half") && is(next(r), "past")) { past = 30; r = next(next(r)); }
		else {
			int v = is(r, "quarter") ? (r = next(r), 15) : a_number(&r);
			if (v > 0 && is(r, "minutes")) r = next(r);
			if (v > 0 && v < 60 && any(r, "past to")) { past = is(r, "to") ? -v : v; r = next(r); } else r = q;
		}
		if ((h = a_number(&r)) < 0) return -1;
		m = past; q = r;
		if (!past) { r = q; if (any(r, "oh o")) r = next(r); int v = a_number(&r); if (v > 0 && v < 60 && !unit(r)) { m = v; q = r; } }
	}
	if (h > 24 || m > 59) return -1;
	if (h > 12 || !h) *open = 0;
	if (any(q, "o'clock oclock")) q = next(q);
	if (any(q, "pm p.m")) { h = h % 12 + 12; *open = 0; q = next(q); }
	else if (any(q, "am a.m")) { h %= 12; *open = 0; q = next(q); }
	else if (any(q, "p a") && is(next(q), "m")) { h = h % 12 + (is(q, "p") ? 12 : 0); *open = 0; q = next(next(q)); }
	else if (is(q, "in") && is(next(q), "the") && any(next(next(q)), "morning afternoon evening")) { h = h % 12 + (is(next(next(q)), "morning") ? 0 : 12); *open = 0; q = skip_words(q, 3); }
	else if (is(q, "tonight") || (is(q, "this") && is(next(q), "evening"))) { h = h % 12 + 12; *open = 0; q = skip_words(q, is(q, "this") ? 2 : 1); }
	*p = q;
	return (h * 60 + m + 1440) % 1440;
}
long time_ahead(const char *line, int now, const char **from, const char **to)
{
	for (const char *p = line; *p; p = next(p)) {
		const char *q = p; long s;
		if (any(q, "in for after of")) q = next(q);
		if ((s = duration(&q))) {
			if (is(q, "from") && is(next(q), "now")) q = next(next(q));
			else if (any(q, "timer alarm countdown")) q = next(q);
			*from = p; *to = ending(q, line);
			return s;
		}
	}
	for (const char *p = line; *p; p = next(p)) {
		const char *q = p; int tomorrow = 0, tonight = 0, open, t;
		if (is(q, "tomorrow")) { tomorrow = 1; q = next(q); if (any(q, "morning")) { tomorrow = 2; q = next(q); } else if (any(q, "evening afternoon night")) { tomorrow = 3; q = next(q); } }
		else if (is(q, "tonight")) { tonight = 1; q = next(q); }
		if (!any(q, "at for by noon midnight")) continue;
		if (any(q, "at for by")) q = next(q);
		if ((t = clock_time(&q, &open)) < 0) continue;
		if (is(q, "tomorrow")) { tomorrow = 1; q = next(q); if (is(q, "morning")) { tomorrow = 2; q = next(q); } }
		if (*p == 'f' && open && !tomorrow) { const char *r = p; if (!*r || !has(line, "alarm timer reminder")) continue; }
		*from = p; *to = ending(q, line);
		if (now < 0) return -1;
		if (open && (tonight || tomorrow == 3)) t += t < 720 ? 720 : 0;
		else if (open && !tomorrow) while (t <= now && t < 720) t += 720;	/* the next time it is that late */
		long d = t - now + (tomorrow ? 1440 : 0);
		while (d <= 0) d += 1440;
		return d * 60;
	}
	return 0;
}
void say_duration(long s, char *out, size_t n)
{
	long h = s / 3600, m = s % 3600 / 60, r = s % 60;
	if (h && m) snprintf(out, n, "%ld hour%s and %ld minute%s", h, h > 1 ? "s" : "", m, m > 1 ? "s" : "");
	else if (h) snprintf(out, n, "%ld hour%s", h, h > 1 ? "s" : "");
	else if (m && r) snprintf(out, n, "%ld minute%s and %ld second%s", m, m > 1 ? "s" : "", r, r > 1 ? "s" : "");
	else if (m) snprintf(out, n, "%ld minute%s", m, m > 1 ? "s" : "");
	else snprintf(out, n, "%ld second%s", r, r == 1 ? "" : "s");
}
void say_clock(int t, char *out, size_t n)
{
	int h = t / 60 % 24, m = t % 60;
	const char *part = h < 12 ? "in the morning" : h < 18 ? "in the afternoon" : "in the evening";
	if (m) snprintf(out, n, "%d:%02d %s", h % 12 ? h % 12 : 12, m, part); else snprintf(out, n, "%d o'clock %s", h % 12 ? h % 12 : 12, part);
}

/* ---------------------------------------------------------------- people */
void to_you(const char *in, char *out, size_t n)
{
	static const char *const turn[][2] = { { "my", "your" }, { "i", "you" }, { "me", "you" }, { "am", "are" }, { "i'm", "you're" },
		{ "i'll", "you'll" }, { "i've", "you've" }, { "i'd", "you'd" }, { "mine", "yours" }, { "myself", "yourself" } };
	size_t k = 0;
	*out = 0;
	for (; *in && k < n; in = next(in)) {
		const char *w = NULL;
		for (size_t i = 0; i < sizeof turn / sizeof *turn; i++) if (is(in, turn[i][0])) w = turn[i][1];
		k += w ? snprintf(out + k, n - k, "%s%s", k ? " " : "", w) : snprintf(out + k, n - k, "%s%.*s", k ? " " : "", (int)wlen(in), in);
	}
}
int is_number(const char *w, size_t n)
{
	size_t d = 0, i = n && *w == '+';
	while (n && strchr(",.:;", w[n - 1])) n--;
	for (; i < n; i++) if (isdigit((unsigned char)w[i])) d++; else if (w[i] != '-') return 0;
	return d >= 3 && d <= 18;
}
#define NOBODY "a an the that it this him her them me us to you saying and if whether when about with in on at for message text sms number note back now please something someone somebody everyone people i we is not them no yes"
int a_person(const char *line, char *name, size_t n, const char **rest)
{
	for (const char *p = line; *p; p = next(p)) {
		if (!any(p, "text message tell ask sms to let inform notify reply answer for send")) continue;
		const char *q = next(p);
		if (any(q, "the") && !any(next(q), "number command base team others")) q = next(q);
		if (any(q, "my our")) q = next(q); else if (any(q, NOBODY)) continue;
		if (!*q || (!isalpha((unsigned char)*q))) continue;
		if (any(p, "to for") && any(q, "send text write message be say tell")) continue;
		size_t k = wlen(q);
		while (k && strchr(",.:;!?", q[k - 1])) k--;
		if (k > 2 && !strncasecmp(q + k - 2, "'s", 2)) continue;
		if (k >= n) k = n - 1;
		for (size_t i = 0; i < k; i++) name[i] = tolower((unsigned char)q[i]);
		name[k] = 0; *rest = next(q);
		static const char *const same[][2] = { { "mom", "mother" }, { "mum", "mother" }, { "mummy", "mother" }, { "dad", "father" }, { "papa", "father" }, { "bro", "brother" } };
		for (size_t i = 0; i < sizeof same / sizeof *same; i++) if (!strcmp(name, same[i][0])) snprintf(name, n, "%s", same[i][1]);
		return 1;
	}
	return 0;
}
int a_name(const char *line, char *name, size_t n)
{
	static const char *const lead[] = { "my name is", "my name's", "the name is", "you can call me", "please call me", "just call me", "call me", "i am called", "people call me", "i go by", "it is", "it's", "i'm", "i am", "this is", "my name to", "me" };
	const char *p = line;
	for (size_t i = 0; i < sizeof lead / sizeof *lead; i++) {
		size_t k = strlen(lead[i]);
		for (const char *q = line; *q; q = next(q)) if (!strncasecmp(q, lead[i], k) && q[k] == ' ') { p = q + k + 1; goto found; }
	}
	if (word_count(line) > 3) return 0;
found:;
	size_t k = 0; int words = 0;
	for (; *p && words < 3 && !any(p, "please from and now aurora thanks thank"); p = next(p), words++) {
		size_t w = wlen(p);
		while (w && strchr(",.;!?", p[w - 1])) w--;
		if (!isalpha((unsigned char)*p)) return 0;
		if (k + w + 2 > n) break;
		if (k) name[k++] = ' ';
		for (size_t i = 0; i < w; i++) name[k++] = i ? p[i] : toupper((unsigned char)p[i]);
	}
	name[k] = 0;
	return k > 0;
}
