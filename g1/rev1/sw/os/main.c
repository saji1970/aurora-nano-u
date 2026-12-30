/* Aurora OS assistant for the Aurora G1 rev 1.
 *
 * Takes a line of plain words (typed on the console here; speech later), picks
 * the matching capability, and shows the answer on the HUD and the console.
 * Capabilities carry a risk level, as in the Aurora OS app SDK (os/sdk-spec):
 * SENSITIVE ones run only after the wearer answers "yes".
 *
 * Commands in their exact words are matched by keyword. For everything else the
 * language model (lang.c) picks the capability, and finds the message in the line.
 * It runs on this processor and needs no connection. It only ever picks from the list
 * below; the "yes" step is outside its reach. Without its file, keywords do all of it. */
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>
#include "aurora.h"
#include "lang.h"

static struct hud hud;
static uint16_t photo[CAM_W * CAM_H];
static uint8_t jpeg[CAM_W * CAM_H * 2];

static void say(const char *fmt, ...)
{
	char buf[160];
	va_list ap;

	va_start(ap, fmt); vsnprintf(buf, sizeof buf, fmt, ap); va_end(ap);
	printf("%s\n", buf);
	/* wrap for the HUD: narrower beside a photo */
	size_t max = hud.photo ? 32 : 62;
	char *p = buf;
	while (*p && hud.lines < 8) {
		size_t n = strlen(p);
		if (n > max) { n = max; while (n > 1 && p[n] != ' ') n--; if (n == 1) n = max; }
		snprintf(hud.say[hud.lines++], sizeof hud.say[0], "%.*s", (int)n, p);
		p += n; while (*p == ' ') p++;
	}
}
static void fail(const char *what, int e) { say("%s: %s", what, strerror(-e)); }

/* ---------------------------------------------------------------- capabilities */
static void c_time(char *arg)
{
	char t[32]; (void)arg;
	int e = modem_time(t, sizeof t);
	if (e) fail("No network time", e); else say("It is %s.", t);
}
/* Ask the modem, open the data link once there is a network, and update the
 * top right corner. Returns 1 if the corner changed. */
static int radio(struct modem_info *m)
{
	static int data;
	char ip[16], was[sizeof hud.right];
	int e = modem_info(m);

	strcpy(was, hud.right);
	if (e) strcpy(hud.right, "no 5G modem");
	else if (!m->registered) { strcpy(hud.right, "5G  searching"); data = 0; unlink("/tmp/data-open"); }
	else {
		if (!data && !modem_data("internet")) {
			data = 1;
			close(open("/tmp/data-open", O_WRONLY | O_CREAT, 0600));	/* netd waits for it */
		}
		snprintf(hud.right, sizeof hud.right, "5G  %d/4%s", m->bars, net_address(ip, sizeof ip) ? "" : "  data");
	}
	return strcmp(was, hud.right) != 0;
}
static void c_signal(char *arg)
{
	struct modem_info m; char ip[16]; (void)arg;
	radio(&m);
	if (!strncmp(hud.right, "no", 2)) { say("The 5G modem does not answer."); return; }
	if (!m.registered) { say("5G: searching for a network."); return; }
	say("5G: %s, %d of 4 bars.", m.oper, m.bars);
	if (net_address(ip, sizeof ip)) say("Mobile data: not connected."); else say("Mobile data: connected, address %s.", ip);
}
static void centre_answer(int e, const char *reply)
{
	if (e == -EDESTADDRREQ) say("No command centre is set up.");
	else if (e) fail("Command centre", e);
	else say("Command centre: %s", reply);
}
static void c_report(char *arg)
{
	char r[120];
	centre_answer(centre_post("/report", "text/plain", arg, strlen(arg), r, sizeof r), r);
}
static void c_text(char *arg)
{
	char *num = strtok(arg, " "), *msg = strtok(NULL, "");
	if (!num || !msg) { say("Say: text <number> <message>"); return; }
	int e = modem_sms(num, msg);
	if (e) fail("Not sent", e); else say("Sent to %s.", num);
}
static int look(void)
{
	int e = camera_grab(photo);
	if (e) { fail("Camera", e); return e; }
	hud.photo = photo;
	return 0;
}
static void c_look(char *arg) { (void)arg; if (!look()) say("This is what the camera sees."); }
static void c_find(char *arg)
{
	for (char *p = arg; *p; p++) *p = tolower((unsigned char)*p);
	char *w = strtok(arg, " ,.?!");
	while (w && !npu_colour_known(w)) w = strtok(NULL, " ,.?!");
	if (!w) { say("I can find red, green, blue or yellow."); return; }
	if (look()) return;
	int r = npu_find_colour(photo, w, hud.box);
	if (r < 0) { fail("NPU", r); return; }
	if (!r) { say("Nothing %s in view.", w); return; }
	hud.boxes = 1; snprintf(hud.tag, sizeof hud.tag, "%s", w);
	int cx = (hud.box[0].x0 + hud.box[0].x1) / 2;
	say("Found something %s, %s.", w, cx < CAM_W / 3 ? "on the left" : cx > CAM_W * 2 / 3 ? "on the right" : "ahead");
}
static void c_person(char *arg)
{
	static const char *const where[3] = { "on the left", "ahead", "on the right" };
	struct person p; int side[3] = { 0 }, sides = 0, said = 0; char t[80] = ""; (void)arg;
	if (look()) return;
	int n = person_in_view(photo, &p);
	if (n < 0) { fail("NPU2", n); return; }
	for (int i = 0; i < n; i++) {
		int cx = (p.at[i].x0 + p.at[i].x1) / 2;
		side[cx < CAM_W / 3 ? 0 : cx > CAM_W * 2 / 3 ? 2 : 1] = 1;
	}
	for (int i = 0; i < 3; i++) sides += side[i];
	for (int i = 0; i < 3; i++) if (side[i]) {
		strcat(t, !said ? " " : ++said == sides ? " and " : ", "); strcat(t, where[i]); said += !said;
	}
	memcpy(hud.box, p.at, sizeof hud.box); hud.boxes = n; strcpy(hud.tag, "person");
	if (n) say(n > 1 ? "Yes, I think there are people%s." : "Yes, I think there is a person%s.", t);
	else say("I see no person. I can miss someone, so please look too.");
	printf("[NPU2: best score %d of at least %d, %d places, %u clocks]\n", p.best, p.threshold, n, p.clocks);
}
static void c_photo(char *arg)
{
	char path[64]; int n = 1, f = -1; (void)arg;
	if (look()) return;
	int len = image_jpeg(photo, CAM_W, CAM_H, 85, jpeg, sizeof jpeg);
	if (len < 0) { fail("Image block", len); return; }
	do snprintf(path, sizeof path, "/data/photos/photo%03d.jpg", n);
	while ((f = open(path, O_WRONLY | O_CREAT | O_EXCL, 0644)) < 0 && errno == EEXIST && ++n < 1000);
	if (f < 0) { fail("Could not save", -errno); return; }
	int ok = write(f, jpeg, len) == (ssize_t)len && !fsync(f);
	int e = errno;
	close(f);
	if (ok) say("Saved %s, %d KB", path, (len + 1023) / 1024); else { unlink(path); fail("Could not save", -e); }
}
static void c_send(char *arg)
{
	char r[120]; (void)arg;

	if (look()) return;
	int len = image_jpeg(photo, CAM_W, CAM_H, 85, jpeg, sizeof jpeg);
	if (len < 0) { fail("Image block", len); return; }
	centre_answer(centre_post("/photo", "image/jpeg", jpeg, len, r, sizeof r), r);
}
static void c_note(char *arg)
{
	if (!*arg) { say("Say: note <what to remember>"); return; }
	FILE *f = fopen("/data/notes.txt", "a");
	int bad = !f || fprintf(f, "%s\n", arg) < 0 || fflush(f) || fsync(fileno(f));
	int e = errno;
	if (f) fclose(f);
	if (bad) fail("Could not save the note", -e); else say("Noted: %s", arg);
}
static void c_notes(char *arg)
{
	char l[128]; int n = 0; (void)arg;
	FILE *f = fopen("/data/notes.txt", "r");
	while (f && fgets(l, sizeof l, f)) { l[strcspn(l, "\n")] = 0; say("%d. %s", ++n, l); }
	if (f) fclose(f);
	if (!n) say("No notes yet.");
}
static void c_status(char *arg)
{
	struct utsname u; struct timespec t; struct statvfs v; struct stat a, b; long kb = 0; char l[80]; (void)arg;
	uname(&u);
	clock_gettime(CLOCK_BOOTTIME, &t);
	FILE *f = fopen("/proc/meminfo", "r");
	while (f && fgets(l, sizeof l, f)) if (sscanf(l, "MemAvailable: %ld", &kb) == 1) break;
	if (f) fclose(f);
	say("Aurora OS, Linux %s on %s", u.release, u.machine);
	say("Up %ld.%ld s, %ld MB of memory free", (long)t.tv_sec, t.tv_nsec / 100000000, kb / 1024);
	if (!stat("/", &a) && !stat("/data", &b) && a.st_dev != b.st_dev && !statvfs("/data", &v))
		say("Storage: %lu KB free", (unsigned long)(v.f_bavail * v.f_frsize / 1024));
	else say("Storage: none");
#ifndef AURORA_EMULATOR
	int s = motion_sensor();
	if (s) fail("Motion sensor", s); else say("Motion sensor: answers");
#endif
	int e = npu_selftest();
	if (e < 0) fail("NPU", e); else say(e ? "NPU: %d wrong results" : "NPU: self test passed", e);
}
static void c_shell(char *arg)
{
	(void)arg;
	printf("BusyBox shell; \"exit\" comes back here.\n"); fflush(stdout);
	pid_t p = fork();
	if (!p) { execl("/bin/busybox", "sh", (char *)NULL); _exit(127); }
	waitpid(p, NULL, 0);
	say("Back.");
}
static void c_off(char *arg) { (void)arg; say("Goodbye."); fflush(stdout); hud_draw(&hud); kill(1, SIGTERM); pause(); }
static void c_help(char *arg);

enum risk { READ, ACT, SENSITIVE };
static const struct cap {
	const char *intent;		/* its name in the language model; NULL: only by keyword */
	const char *words;		/* any of these selects it */
	enum risk risk;
	int needs_arg;			/* the rest of the line after the word is the argument */
	void (*run)(char *);
	const char *help;
} caps[] = {
	{ "text",   "text sms",               SENSITIVE, 1, c_text,   "text <number> <message>" },
	{ "report", "report",                 SENSITIVE, 1, c_report, "report <message>" },
	{ "send",   "send",                   SENSITIVE, 0, c_send,   "send photo" },
	{ "note",   "note remember",          ACT,       1, c_note,   "note <something>" },
	{ "notes",  "notes",                  READ,      0, c_notes,  "notes" },
	{ "find",   "find where",             READ,      1, c_find,   "find red" },
	{ "person", "person people anyone anybody someone somebody", READ, 0, c_person, "is there a person in view" },
	{ "photo",  "photo picture",          ACT,       0, c_photo,  "take a photo" },
	{ "look",   "look see camera",        READ,      0, c_look,   "look" },
	{ "signal", "signal network 5g",      READ,      0, c_signal, "signal" },
	{ "time",   "time clock date",        READ,      0, c_time,   "time" },
	{ "status", "status system",          READ,      0, c_status, "status" },
	{ NULL,     "shell",                  ACT,       0, c_shell,  "shell" },
	{ "off",    "off shutdown poweroff",  SENSITIVE, 0, c_off,    "power off" },
	{ "help",   "help",                   READ,      0, c_help,   "help" },
};
#define NCAPS (int)(sizeof caps / sizeof caps[0])

static void c_help(char *arg)
{
	char l[256] = "You can say: "; (void)arg;
	for (int i = 0; i < NCAPS; i++) { strcat(l, caps[i].help); strcat(l, i + 1 < NCAPS ? ", " : "."); }
	/* say() takes 160 characters: two halves */
	char *cut = l + 120; while (*cut != ' ') cut--;
	*cut = 0; say("%s", l); say("%s", cut + 1);
}

static int has_word(const char *list, const char *w, size_t n)
{
	for (const char *p = list; *p; p += strcspn(p, " "), p += *p == ' ')
		if (strcspn(p, " ") == n && !strncmp(p, w, n)) return 1;
	return 0;
}
/* First word of the line that names a capability; *arg = the text after it. */
static const struct cap *match(char *line, char **arg)
{
	for (char *p = line; *p; ) {
		size_t n = strcspn(p, " ");
		char w[24]; size_t k = 0;
		for (size_t i = 0; i < n && k < sizeof w - 1; i++) if (isalnum((unsigned char)p[i])) w[k++] = tolower((unsigned char)p[i]);
		w[k] = 0;
		for (int i = 0; k && i < NCAPS; i++)
			if (has_word(caps[i].words, w, k)) { *arg = p + n + strspn(p + n, " "); return &caps[i]; }
		p += n; p += strspn(p, " ");
	}
	return NULL;
}

/* From this certainty on the wearer gets what the model picked; a little below it, a question. */
#define SURE	0.80f
#define MAYBE	0.45f

static struct lang said;			/* what the model made of the line */
static long said_ms;

static int by_name(const struct cap *c, const char *intent) { return c->intent && !strcmp(c->intent, intent); }

/* A command in its exact words: the whole line is a keyword or a help text, or it begins
 * with the word of a command that takes a message, a number or a colour. */
static const struct cap *exact(char *line, char **arg)
{
	size_t n = strcspn(line, " ");
	char w[24];

	*arg = line + n + strspn(line + n, " ");
	for (int i = 0; i < NCAPS; i++) if (!strcasecmp(line, caps[i].help)) return &caps[i];
	if (!n || n >= sizeof w) return NULL;
	for (size_t i = 0; i <= n; i++) w[i] = i < n ? tolower((unsigned char)line[i]) : 0;
	for (int i = 0; i < NCAPS; i++) {
		const struct cap *c = &caps[i];
		if (!has_word(c->words, w, n)) continue;
		if (!**arg) return c;
		if (c->run == c_text) return isdigit((unsigned char)**arg) || **arg == '+' ? c : NULL;
		if (c->run == c_note || c->run == c_report) {
			if (!strncasecmp(*arg, "to self ", 8)) *arg += 8;
			if (!strncasecmp(*arg, "that ", 5)) *arg += 5;
			return c;
		}
		if (c->run == c_find && npu_colour_known(*arg)) return c;
	}
	return NULL;
}
/* Puts "number message" into out for c_text: the number is the first word with three digits or more. */
static void text_argument(const char *line, char *out, size_t n)
{
	*out = 0;
	for (const char *p = line; *p; ) {
		size_t k = strcspn(p, " "), digits = 0, len = *p == '+';
		while (len < k && (isdigit((unsigned char)p[len]) || p[len] == '-')) digits += p[len++] != '-';
		if (digits >= 3 && (len == k || strchr(",.:;", p[len]))) {
			if (said.from && said.to > p + len) {
				const char *m = said.from > p + len ? said.from : p + k + strspn(p + k, " ");
				if (m < said.to) snprintf(out, n, "%.*s %.*s", (int)len, p, (int)(said.to - m), m);
			} else if (said.from) snprintf(out, n, "%.*s %.*s", (int)len, p, (int)(said.to - said.from), said.from);
			return;
		}
		p += k; p += strspn(p, " ");
	}
}
/* What does the line ask for? *arg points to its argument, in the line or in room (200 bytes);
 * *ask is set when the model is not certain. */
static const struct cap *understand(char *line, char **arg, char *room, int *ask)
{
	const struct cap *c = exact(line, arg);
	struct timespec a, b;

	*ask = 0;
	clock_gettime(CLOCK_MONOTONIC, &a);
	if ((c && !(c->run == c_text && **arg)) || lang_read(line, &said))
		return c ? c : match(line, arg);
	clock_gettime(CLOCK_MONOTONIC, &b);
	said_ms = (b.tv_sec - a.tv_sec) * 1000 + (b.tv_nsec - a.tv_nsec) / 1000000;
	printf("[language model: %s, %d %% sure, %ld ms]\n", said.intent, (int)(said.sure * 100), said_ms);
	if (c) {					/* "text 555 ...": the model only finds the message */
		if (by_name(c, said.intent) && said.sure >= SURE) { text_argument(line, room, 200); if (strchr(room, ' ')) *arg = room; }
		return c;
	}
	if (said.sure < MAYBE) return NULL;
	for (int i = 0; i < NCAPS; i++) if (by_name(&caps[i], said.intent)) c = &caps[i];
	if (!c) return NULL;
	/* "is someone over there" taken for "look": looking for people shows the picture as well */
	if (c->run == c_look) {
		const struct cap *k = match(line, arg);
		if (k && k->run == c_person) c = k;
	}
	*arg = line;
	if (c->run == c_text) { text_argument(line, room, 200); *arg = room; }
	else if (c->run == c_note || c->run == c_report) {
		snprintf(room, 200, "%.*s", said.from ? (int)(said.to - said.from) : 0, said.from ? said.from : "");
		*arg = room;
	}
	*ask = said.sure < SURE;
	return c;
}

int main(void)
{
	char line[200], held[200], room[200];
	const struct cap *waiting = NULL;
	int ask = 0;

	setvbuf(stdout, NULL, _IOLBF, 0);
	int e = hud_open();
	if (e) printf("HUD: %s, console only\n", strerror(-e));
	strcpy(hud.left, "AURORA");
#ifdef AURORA_EMULATOR
	printf("\nAurora OS in the emulator (RISC-V). Camera, NPU, JPEG and modem are software stand-ins.\n");
#else
	printf("\nAurora OS on the Aurora G1 (RISC-V)\n");
#endif
	e = lang_open();
	if (e) printf("Language model: %s, keywords only\n", strerror(-e));
	c_signal(NULL);
	say(e ? "Hello. Say \"help\" for what I can do." : "Hello. Tell me what you need, in your own words.");
	hud_draw(&hud);

	int keys = buttons_open();		/* -1 without buttons: poll() passes over it */
	for (;;) {
		struct pollfd in[2] = { { 0, POLLIN, 0 }, { keys, POLLIN, 0 } };
		const char *press = NULL;
		struct modem_info m;
		if (radio(&m)) hud_draw(&hud);
		printf("aurora> "); fflush(stdout);
		do {
			if (!poll(in, 2, 2000)) { if (radio(&m)) hud_draw(&hud); }
			else if (in[1].revents) press = button_line(keys, waiting != NULL);
		} while (!press && !in[0].revents);
		if (press) { snprintf(line, sizeof line, "%s", press); printf("[button] %s\n", line); }
		else if (!fgets(line, sizeof line, stdin)) return 0;	/* init starts a new one */
		line[strcspn(line, "\r\n")] = 0;
		if (!line[0]) continue;
		snprintf(hud.you, sizeof hud.you, "%.79s", line);
		hud.lines = 0; hud.photo = NULL; hud.boxes = 0;

		char *arg = line;
		const struct cap *c;
		const struct cap *was = waiting;
		waiting = NULL;
		if (was && !strcasecmp(line, "yes")) was->run(held);
		else if (was && !strcasecmp(line, "no")) say("Cancelled.");
		/* anything else cancels too, and is a new command */
		else if (!(c = press ? match(line, &arg) : understand(line, &arg, room, &ask)))
			say("I can not help with that. Say \"help\" for what I can do.");
		else if (c->needs_arg && !*arg) c->run(arg);		/* says what is missing */
		else if (c->risk == SENSITIVE || (!press && ask)) {
			waiting = c;
			strcpy(held, arg);
			if (c->run == c_text) say("Send this to %.*s: \"%s\"? Say yes or no.", (int)strcspn(arg, " "), arg, arg + strcspn(arg, " ") + (strchr(arg, ' ') != NULL));
			else if (c->run == c_report) say("Send this: \"%s\"? Say yes or no.", arg);
			else if (c->run == c_note) say("Do you mean the note \"%s\"? Say yes or no.", arg);
			else if (c->risk == SENSITIVE) say("%s? Say yes or no.", c->help);
			else say("Do you mean: %s? Say yes or no.", c->run == c_find ? "find a colour" : c->help);
		} else c->run(arg);
		hud_draw(&hud);
	}
}
