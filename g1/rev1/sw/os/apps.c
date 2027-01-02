/* Apps in the conversation. An app is a folder with app.json, which says what the app can do and how
 * people ask for it, and a program called "run". Aurora OS understands the wearer, asks for what is
 * missing, gets the "yes" where one is due, and then talks to the program in plain lines of text:
 *
 *	to the app	do NAME, with BLANK VALUE, go; later: heard TEXT, yes, no, stop
 *	from the app	say TEXT, show TEXT, expect A,B,C, ask TEXT; the end of the program ends the talk
 *
 * A program runs under a user of its own and sees only its own folder for data. */
#include <ctype.h>
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <sys/prctl.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>
#include "apps.h"
#include "aurora.h"
#include "speech.h"
#include "words.h"

/* ------------------------------------------------------------ just enough JSON */
struct js { const char *p; int bad; };
static void blank(struct js *j) { while (*j->p && strchr(" \t\r\n", *j->p)) j->p++; }
static int eat(struct js *j, char c) { blank(j); if (*j->p != c) return 0; j->p++; return 1; }
static void text(struct js *j, char *out, size_t n)
{
	size_t k = 0;
	if (!eat(j, '"')) { j->bad = 1; *out = 0; return; }
	while (*j->p && *j->p != '"') {
		unsigned char c = *j->p++;
		if (c == '\\' && *j->p) {
			c = *j->p++;
			if (c == 'n' || c == 't' || c == 'r') c = ' ';
			else if (c == 'u') { unsigned u = 0; if (sscanf(j->p, "%4x", &u) != 1 || strlen(j->p) < 4) { j->bad = 1; break; } j->p += 4; c = u < 127 ? u : '?'; }
		}
		if (c < 32 || c > 126) c = c == 0xE2 || c < 128 ? ' ' : '?';
		if (k + 1 < n) out[k++] = c;
	}
	out[k] = 0;
	if (*j->p) j->p++; else j->bad = 1;
}
static void skip(struct js *j, int deep)
{
	char t[8];
	blank(j);
	if (deep > 16) { j->bad = 1; return; }
	if (*j->p == '"') text(j, t, sizeof t);
	else if (*j->p == '{' || *j->p == '[') {
		char end = *j->p++ == '{' ? '}' : ']';
		if (eat(j, end)) return;
		do { if (end == '}') { text(j, t, sizeof t); if (!eat(j, ':')) j->bad = 1; } skip(j, deep + 1); } while (!j->bad && eat(j, ','));
		if (!eat(j, end)) j->bad = 1;
	} else { size_t n = strcspn(j->p, ",]} \t\r\n"); if (!n) j->bad = 1; j->p += n; }
}
static int yes(struct js *j) { blank(j); int v = !strncmp(j->p, "true", 4); skip(j, 0); return v; }
#pragma GCC diagnostic ignored "-Wdangling-else"	/* the "else" of the two lists below belongs where it seems */
#define OBJECT(j, key) char key[24]; if (!eat(j, '{')) (j)->bad = 1; else if (!eat(j, '}')) \
	for (int more = 1; more && !(j)->bad; more = eat(j, ',') || (!eat(j, '}') && ((j)->bad = 1, 0))) \
		if (text(j, key, sizeof key), !eat(j, ':')) (j)->bad = 1; else
#define LIST(j) if (!eat(j, '[')) (j)->bad = 1; else if (!eat(j, ']')) \
	for (int more_ = 1; more_ && !(j)->bad; more_ = eat(j, ',') || (!eat(j, ']') && ((j)->bad = 1, 0)))

static struct app *app[16]; static int apps;

static void read_param(struct js *j, struct app_can *c)
{
	struct app_param none, *p = c->params < 6 ? &c->param[c->params++] : &none; char t[24];
	memset(p, 0, sizeof *p); p->needed = 1;
	OBJECT(j, k) {
		if (!strcmp(k, "name")) text(j, p->name, sizeof p->name);
		else if (!strcmp(k, "ask")) text(j, p->ask, sizeof p->ask);
		else if (!strcmp(k, "required")) p->needed = yes(j);
		else if (!strcmp(k, "type")) { text(j, t, sizeof t); p->number = !strcmp(t, "number") || !strcmp(t, "integer"); }
		else if (!strcmp(k, "enum")) { LIST(j) { text(j, t, sizeof t); if (p->choices < 12) strcpy(p->choice[p->choices++], t); } }
		else skip(j, 0);
	}
	if (!p->ask[0]) snprintf(p->ask, sizeof p->ask, "What is the %s?", p->name);
}
static void read_can(struct js *j, struct app *a)
{
	struct app_can *c = a->cans < 8 ? &a->can[a->cans] : NULL; char t[80];
	if (!c) { skip(j, 0); return; }
	a->cans++;
	OBJECT(j, k) {
		if (!strcmp(k, "id")) { text(j, t, sizeof t); char *d = strrchr(t, '.'); snprintf(c->id, sizeof c->id, "%.23s", d ? d + 1 : t); }
		else if (!strcmp(k, "title")) text(j, c->title, sizeof c->title);
		else if (!strcmp(k, "confirm")) text(j, c->confirm, sizeof c->confirm);
		else if (!strcmp(k, "risk")) { text(j, t, sizeof t); c->risk = !strcmp(t, "read") ? APP_READ : !strcmp(t, "act") ? APP_ACT : APP_SENSITIVE; }
		else if (!strcmp(k, "params")) { LIST(j) read_param(j, c); }
		else if (!strcmp(k, "examples")) { LIST(j) { text(j, t, sizeof t); if (c->examples < 12) strcpy(c->example[c->examples++].say, t); } }
		else skip(j, 0);
	}
	if (!c->id[0] || !isalnum((unsigned char)c->id[0])) j->bad = 1;
}
/* what the model makes of an example without its blanks */
static void sense_of(const char *say, float *v)
{
	char t[80]; size_t n = 0; struct lang l;
	for (const char *p = say; *p; p++) { if (*p == '{') { p += strcspn(p, "}"); if (!*p) break; continue; } t[n++] = *p; }
	t[n] = 0;
	memset(v, 0, 128 * sizeof *v);
	if (!lang_read(t, &l)) memcpy(v, l.sense, sizeof l.sense);
}
static void load(const char *dir, const char *name)
{
	static char file[32768]; char path[200];
	if (apps == 16 || name[0] == '.' || strlen(dir) + strlen(name) > 100) return;
	snprintf(path, sizeof path, "%.80s/%.100s/app.json", dir, name);
	int f = open(path, O_RDONLY | O_CLOEXEC);
	if (f < 0) return;
	ssize_t n = read(f, file, sizeof file - 1); close(f);
	struct app *a = calloc(1, sizeof *a);
	if (!a || n <= 0) { free(a); return; }
	file[n] = 0;
	struct js js = { file, 0 }, *j = &js;
	OBJECT(j, k) {
		if (!strcmp(k, "appId")) text(j, a->id, sizeof a->id);
		else if (!strcmp(k, "appName")) text(j, a->name, sizeof a->name);
		else if (!strcmp(k, "capabilities")) { LIST(j) read_can(j, a); }
		else skip(j, 0);
	}
	snprintf(a->dir, sizeof a->dir, "%.60s/%.58s", dir, name);
	snprintf(path, sizeof path, "%s/run", a->dir);
	const char *why = js.bad ? "app.json has a mistake" : !a->name[0] || strspn(a->id, "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._") != strlen(a->id) || a->id[0] == '.' || !a->id[0] ? "appId or appName is missing or odd" :
		!a->cans ? "no capabilities" : access(path, X_OK) ? "no program \"run\"" : NULL;
	for (int i = 0; i < apps && !why; i++) if (!strcmp(app[i]->id, a->id)) why = "installed twice";
	if (why) { printf("[app %s: %s near character %d]\n", name, why, (int)(js.p - file)); free(a); return; }
	unsigned h = 0; for (const char *p = a->id; *p; p++) h = h * 31 + (unsigned char)*p;
	a->uid = 20000 + h % 20000;				/* the same after every start, for its data */
	for (struct app_can *c = a->can; c < a->can + a->cans; c++) for (int i = 0; i < c->examples; i++) sense_of(c->example[i].say, c->example[i].sense);
	app[apps++] = a;
}
int apps_load(void)
{
	const char *own = getenv("AURORA_APPS"); const char *dirs[] = { own ? own : "/apps", DATA "/apps", "/tmp/apps" };

	while (apps) free(app[--apps]);
	for (int i = 0; i < (own ? 1 : 3); i++) {
		struct dirent **e; int n = scandir(dirs[i], &e, NULL, alphasort);
		for (int k = 0; k < n; k++) { load(dirs[i], e[k]->d_name); free(e[k]); }
		if (n >= 0) free(e);
	}
	return apps;
}
struct app *app_number(int i) { return i < apps ? app[i] : NULL; }
void apps_expect(void)
{
	for (int i = 0; i < apps; i++) {
		speech_expect(app[i]->name, .7f);
		for (struct app_can *c = app[i]->can; c < app[i]->can + app[i]->cans; c++)
			for (int k = 0; k < c->params; k++) for (int q = 0; q < c->param[k].choices; q++) speech_expect(c->param[k].choice[q], .7f);
	}
}

/* ------------------------------------------------------------ which app, and with what */
static size_t wlen(const char *p) { return strcspn(p, " "); }
static int same(const char *a, const char *b)
{
	size_t n = wlen(a), m = wlen(b);
	while (n && strchr(",.!?;:", a[n - 1])) n--;
	return n == m && !strncasecmp(a, b, n);
}
/* Lays the example over the line: words must agree, a blank takes one word or more. */
static int lay(const char *e, const char *l, struct app_can *c, int fill)
{
	if (!*e) return !*l;
	if (*e != '{') return *l && same(l, e) && lay(skip_words(e, 1), skip_words(l, 1), c, fill);
	const char *after = e + strcspn(e, "}"); if (!*after) return 0;
	struct app_param *p = NULL;
	for (int i = 0; i < c->params; i++) if (strlen(c->param[i].name) == (size_t)(after - e - 1) && !strncmp(c->param[i].name, e + 1, after - e - 1)) p = &c->param[i];
	after++; after += strspn(after, " ");
	for (const char *to = skip_words(l, 1); *l; to = skip_words(to, 1)) {
		if (lay(after, to, c, 0)) {
			char v[160]; const char *z = to; while (z > l && z[-1] == ' ') z--;
			snprintf(v, sizeof v, "%.*s", (int)(z - l), l);
			if (p && !fill) { struct app_param t = *p; return app_fill(&t, v); }
			if (p && !app_fill(p, v)) return 0;
			return lay(after, to, c, fill);
		}
		if (!*to) break;
	}
	return 0;
}
int app_fill(struct app_param *p, const char *line)
{
	while (*line == ' ') line++;
	if (!*line) return 0;
	if (p->choices) {
		for (int i = 0; i < p->choices; i++) {
			char w[24]; size_t k = 0;
			for (const char *q = p->choice[i]; *q; q++) w[k++] = *q == ' ' ? '_' : tolower((unsigned char)*q);
			w[k] = 0;
			if (has(line, w)) { strcpy(p->value, p->choice[i]); return 1; }
		}
		return 0;
	}
	if (p->number) {
		for (const char *q = line; *q; q = skip_words(q, 1)) {
			const char *t = q; int v;
			if (same(q, "a") || same(q, "an")) { if (word_count(line) > 2) continue; }
			if ((v = a_number(&t)) >= 0) { sprintf(p->value, "%d", v); return 1; }
		}
		return 0;
	}
	snprintf(p->value, sizeof p->value, "%s", line);
	return 1;
}
struct app_param *app_missing(struct app_can *c)
{
	for (int i = 0; i < c->params; i++) if (c->param[i].needed && !c->param[i].value[0]) return &c->param[i];
	return NULL;
}
static struct app_can *fresh(struct app_can *c) { for (int i = 0; i < c->params; i++) c->param[i].value[0] = 0; return c; }

/* Does the line share a word that means something with an example? */
static int shared(const char *line, const char *say)
{
	static const char small[] = "a an the to of in on at for and or is are am was do does did can could would will i you me my your it this that what what's how please with be have has want need like tell give show get let know i'd i'm some something any anything there from up out find make go";
	for (const char *q = say; *q; q = skip_words(q, 1)) {
		char w[40]; size_t n = wlen(q);
		while (n && strchr(",.!?;:", q[n - 1])) n--;
		if (!n || n >= sizeof w || *q == '{') continue;
		snprintf(w, sizeof w, "%.*s", (int)n, q);
		if (!has(w, small) && has(line, w)) return 1;
	}
	return 0;
}

int apps_match(const char *line, const struct lang *l, struct app_pick *best)
{
	char named[32], t[200]; const char *bare = line;

	*best = (struct app_pick){ 0 };
	/* "please ..." and "can you ..." are manners, not meaning */
	for (;;) {
		if (has(bare, "please") && same(bare, "please")) bare = skip_words(bare, 1);
		else if ((same(bare, "can") || same(bare, "could") || same(bare, "would")) && same(skip_words(bare, 1), "you")) bare = skip_words(bare, 2);
		else break;
	}
	snprintf(t, sizeof t, "%s", bare);
	size_t n = strlen(t); if (n > 7 && !strcasecmp(t + n - 7, " please")) t[n - 7] = 0;
	for (int blanks = 0; blanks < 2; blanks++)	/* "greet someone" comes before "greet {friend}" */
	for (int i = 0; i < apps; i++) for (struct app_can *c = app[i]->can; c < app[i]->can + app[i]->cans; c++)
		for (int k = 0; k < c->examples; k++) {
			if (blanks != (strchr(c->example[k].say, '{') != NULL)) continue;
			fresh(c);
			if (lay(c->example[k].say, t, c, 1)) { *best = (struct app_pick){ app[i], c, 1, 1 }; return 1; }
		}
	for (int i = 0; i < apps; i++) {
		size_t k = 0; for (const char *q = app[i]->name; *q; q++) named[k++] = *q == ' ' ? '_' : tolower((unsigned char)*q);
		named[k] = 0;
		int called = has(line, named);			/* the wearer said its name */
		for (struct app_can *c = app[i]->can; c < app[i]->can + app[i]->cans; c++) {
			float s = 0; int w = 0;
			for (int e = 0; e < c->examples; e++) w |= shared(line, c->example[e].say);
			for (int e = 0; e < c->examples && l; e++) { float d = 0; for (int q = 0; q < 128; q++) d += c->example[e].sense[q] * l->sense[q]; if (d > s) s = d; }
			if (w) s += .15f;			/* best of several amounts on CLINC150's apps, lang/apps.py */
			if (called) s = .9f + .1f * s;
			if (s > best->sure) *best = (struct app_pick){ app[i], c, s, 0 };
		}
	}
	if (!best->app) return 0;
	struct app_can *c = fresh(best->can);
	/* blanks of a known kind are found anywhere; free text is asked for, unless the words around it are there */
	for (int i = 0; i < c->params; i++) {
		struct app_param *p = &c->param[i];
		if (p->choices || p->number) { app_fill(p, line); continue; }
		for (int e = 0; e < c->examples && !p->value[0]; e++) {
			const char *say = c->example[e].say, *at = strchr(say, '{'), *w = at; char mark[26];
			snprintf(mark, sizeof mark, "{%.23s}", p->name);
			if (!(at = strstr(say, mark)) || at == say) continue;
			for (w = at - 1; w > say && w[-1] != ' '; w--);	/* the word in front of the blank */
			const char *after = at + strlen(mark); after += strspn(after, " ");
			for (const char *q = line; *q && !p->value[0]; q = skip_words(q, 1)) if (same(q, w)) {
				const char *from = skip_words(q, 1), *to = from + strlen(from);
				if (*after) { for (to = from; *to && !same(to, after); to = skip_words(to, 1)); if (!*to) break; while (to > from && to[-1] == ' ') to--; }
				if (to > from) snprintf(p->value, sizeof p->value, "%.*s", (int)(to - from), from);
			}
		}
	}
	return 1;
}
void app_question(const struct app_can *c, char *out, size_t n)
{
	size_t k = 0;
	for (const char *p = c->confirm[0] ? c->confirm : c->title; *p && k + 1 < n; ) {
		if (*p == '{') {
			size_t w = strcspn(p, "}"); int i;
			for (i = 0; i < c->params; i++) if (strlen(c->param[i].name) == w - 1 && !strncmp(c->param[i].name, p + 1, w - 1)) break;
			if (p[w] && i < c->params) { k += snprintf(out + k, n - k, "%s", c->param[i].value); if (k >= n) k = n - 1; p += w + 1; continue; }
		}
		out[k++] = *p++;
	}
	out[k] = 0;
}

/* ------------------------------------------------------------ the running app */
static pid_t pid; static int to_app = -1, from_app = -1; static app_say *say_; static char buf[1024]; static size_t have;

void app_stop(void)
{
	if (to_app >= 0) { if (write(to_app, "stop\n", 5) < 0) {} close(to_app); }
	if (from_app >= 0) close(from_app);
	to_app = from_app = -1;
	if (pid > 0) {
		for (int i = 0; i < 20; i++) { if (waitpid(pid, NULL, WNOHANG)) { pid = 0; return; } usleep(10000); }
		kill(-pid, SIGKILL); waitpid(pid, NULL, 0);
	}
	pid = 0;
}
static int send_line(const char *a, const char *b, const char *c)
{
	char t[400]; int n = snprintf(t, sizeof t, "%s%s%s%s%s\n", a, *b ? " " : "", b, *c ? " " : "", c);
	return n < (int)sizeof t && write(to_app, t, n) == n ? 0 : -EPIPE;
}
/* follows what the app says until it asks, ends or takes too long */
static int follow(void)
{
	for (;;) {
		char *nl;
		while ((nl = memchr(buf, '\n', have))) {
			char l[400]; size_t n = nl - buf;
			snprintf(l, sizeof l, "%.*s", (int)n, buf);
			have -= n + 1; memmove(buf, nl + 1, have);
			for (char *c = l; *c; c++) if ((unsigned char)*c < 32 || (unsigned char)*c > 126) *c = ' ';
			if (!strncmp(l, "say ", 4)) say_(l + 4, 1);
			else if (!strncmp(l, "show ", 5)) say_(l + 5, 0);
			else if (!strncmp(l, "ask ", 4)) { say_(l + 4, 1); return 1; }
			else if (!strncmp(l, "expect ", 7)) { for (char *w = strtok(l + 7, ","); w; w = strtok(NULL, ",")) speech_expect(w + strspn(w, " "), 1); }
			else if (l[0]) printf("[app said something unknown: %s]\n", l);
		}
		if (have == sizeof buf) { app_stop(); return -EMSGSIZE; }
		struct pollfd p = { from_app, POLLIN, 0 };
		if (poll(&p, 1, 10000) <= 0) { app_stop(); return -ETIMEDOUT; }
		ssize_t r = read(from_app, buf + have, sizeof buf - have);
		if (r <= 0) {
			int st = 0; close(to_app); close(from_app); to_app = from_app = -1;
			for (int i = 0; i < 100 && !waitpid(pid, &st, WNOHANG); i++) { if (i == 99) { kill(-pid, SIGKILL); waitpid(pid, NULL, 0); } usleep(10000); }
			pid = 0;
			return WIFEXITED(st) && !WEXITSTATUS(st) ? 0 : -ECHILD;
		}
		have += r;
	}
}
int app_start(struct app *a, struct app_can *c, app_say *say)
{
	int in[2], out[2]; char home[200];

	app_stop();
	signal(SIGPIPE, SIG_IGN);
	if (pipe2(in, O_CLOEXEC)) return -errno;
	if (pipe2(out, O_CLOEXEC)) { int e = -errno; close(in[0]); close(in[1]); return e; }
	mkdir(DATA "/app-data", 0711); chmod(DATA "/app-data", 0711);	/* apps pass through it, each to its own folder */
	char *all = realpath(DATA "/app-data", NULL);		/* the app starts in its own folder, so no short paths */
	snprintf(home, sizeof home, "%.120s/%s", all ? all : DATA "/app-data", a->id); free(all);
	mkdir(home, 0700);
	if (!getuid() && chown(home, a->uid, a->uid)) home[0] = 0;
	fflush(stdout);
	pid = fork();
	if (!pid) {
		setpgid(0, 0);
		struct rlimit mem = { 24 << 20, 24 << 20 }, few = { 32, 32 };
		setrlimit(RLIMIT_DATA, &mem); setrlimit(RLIMIT_NOFILE, &few);
		prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0);
		dup2(in[0], 0); dup2(out[1], 1);
#ifndef AURORA_EMULATOR				/* there its maker reads the error messages in the Terminal window */
		int null = open("/dev/null", O_WRONLY); if (null >= 0) dup2(null, 2);
#endif
		for (int f = 3; f < 64; f++) close(f);
		if (!getuid() && (setgroups(0, NULL) || setgid(a->uid) || setuid(a->uid))) _exit(126);
		if (chdir(a->dir)) _exit(126);
		char d[220], path[200]; snprintf(d, sizeof d, "APP_DATA=%s", home);
		char *env[] = { d, getenv("AURORA_APPS") ? "PATH=/bin:/usr/bin" : "PATH=/bin", NULL };
		signal(SIGPIPE, SIG_DFL);
		snprintf(path, sizeof path, "%s/run", a->dir[0] == '/' ? a->dir : ".");
		execle(path, "run", (char *)NULL, env);
		_exit(127);
	}
	close(in[0]); close(out[1]); to_app = in[1]; from_app = out[0]; say_ = say; have = 0;
	if (pid < 0) { app_stop(); return -EAGAIN; }
	int e = send_line("do", c->id, "");
	for (int i = 0; i < c->params && !e; i++) if (c->param[i].value[0]) e = send_line("with", c->param[i].name, c->param[i].value);
	if (!e) e = send_line("go", "", "");
	return follow();
}
int app_answer(const char *line, int yes_no)
{
	if (to_app < 0) return -ENOENT;
	if (yes_no < 0) send_line("heard", line, ""); else send_line(yes_no ? "yes" : "no", "", "");
	return follow();
}
