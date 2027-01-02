/* Aurora OS assistant for the Aurora G1 rev 1.
 *
 * A conversation with the wearer, typed or spoken (voice.c). Each line goes through understand():
 *
 *   1. Is it the answer to what Aurora has just asked? (yes, no, a number, a name, a correction)
 *   2. Does it point back? ("again", "and the blue one", "send it", "tell her I'm late")
 *   3. Else the language model (lang.c) picks one of the capabilities below, or small talk (talk.c),
 *      or an app (apps.c) says that it can do it.
 *
 * Capabilities carry a risk level, as in the Aurora OS app SDK (os/sdk-spec): SENSITIVE ones run only
 * after a clear "yes". Everything runs on this processor and needs no connection. Without the file of
 * the language model, exact commands still work by keyword. */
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
#include "apps.h"
#include "aurora.h"
#include "lang.h"
#include "speech.h"
#include "talk.h"
#include "voice.h"
#include "words.h"

static struct hud hud;
static uint16_t photo[CAM_W * CAM_H];
static uint8_t jpeg[CAM_W * CAM_H * 2];

static char spoken[1024];			/* the answer so far, as it is said */
static char said_last[1024];			/* the answer before this line, for "say that again" */

static void put(const char *buf, int aloud)
{
	printf("%s\n", buf);
	if (aloud) { size_t n = strlen(spoken); snprintf(spoken + n, sizeof spoken - n, "%s%s", n ? " " : "", buf); }
	/* wrap for the HUD: narrower beside a photo */
	size_t max = hud.photo ? 32 : 62;
	const char *p = buf;
	while (*p && hud.lines < 8) {
		size_t n = strlen(p);
		if (n > max) { n = max; while (n > 1 && p[n] != ' ') n--; if (n == 1) n = max; }
		snprintf(hud.say[hud.lines++], sizeof hud.say[0], "%.*s", (int)n, p);
		p += n; while (*p == ' ') p++;
	}
}
/* say: shown and spoken. show: only shown, for what nobody wants to listen to. */
#define PRINTER(name, aloud) static void __attribute__((format(printf, 1, 2))) name(const char *fmt, ...) \
	{ char buf[400]; va_list ap; va_start(ap, fmt); vsnprintf(buf, sizeof buf, fmt, ap); va_end(ap); put(buf, aloud); }
PRINTER(say, 1)
PRINTER(show, 0)
#define COLOURS "red green blue yellow"
#define ANY(...) ({ static const char *const l_[] = { __VA_ARGS__, NULL }; pick_one(l_); })
static void fail(const char *what, int e) { say("%s: %s.", what, strerror(-e)); }

/* The conversation: what Aurora waits for, and what was talked about last. */
enum wait { NOTHING, YES_NO, WHO, NUMBER, MESSAGE, WHEN, COLOUR, NAME, WEARER, BLANK, APP };
enum draft_kind { NONE, TEXT, REPORT, NOTE };
static struct {
	enum wait wait;
	int tries;				/* answers that did not fit */
	void (*yes)(void);			/* what a "yes" does */
	enum draft_kind draft; char person[32], number[24], message[200];	/* the message being written */
	char friend_[32];			/* whom "him", "her" and "them" mean */
	char remind[120];			/* waits for its time */
	const struct cap *last; char last_arg[200];	/* the last thing done, for "again" */
	int have_photo, jpeg_len; char photo_path[64];	/* the last picture, for "send it" and "delete it" */
	int last_talk; char intent[9];		/* the last answer was small talk of this kind */
	struct app_pick app;
	int lost;				/* lines in a row that made no sense */
} now;
static void ask(enum wait w) { now.wait = w; now.tries = 0; }
static void ask_yes(void (*yes)(void)) { now.yes = yes; ask(YES_NO); }

/* ---------------------------------------------------------------- capabilities */
static void c_time(char *arg)
{
	char t[32];
	int e = modem_time(t, sizeof t), h, m;
	if (e || sscanf(t + 11, "%d:%d", &h, &m) != 2) { say("I don't know the time yet. I get it from the mobile network."); return; }
	static const char *const month[] = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" };
	int mo = atoi(t + 5), d = atoi(t + 8);
	char c[40]; say_clock(h * 60 + m, c, sizeof c);
	if (arg && has(arg, "date day month year today today's") && mo >= 1 && mo <= 12) say("It's %s %d, %.4s.", month[mo - 1], d, t); else say("It's %s.", c);
}
static int minutes_now(void)
{
	char t[32]; int h, m;
	return !modem_time(t, sizeof t) && sscanf(t + 11, "%d:%d", &h, &m) == 2 ? h * 60 + m : -1;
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
	if (!strncmp(hud.right, "no", 2)) { say("The modem does not answer."); return; }
	if (!m.registered) { say("I'm still searching for a network."); return; }
	static const char *const how[] = { "very weak", "weak", "fair", "good", "very good" };
	int off = net_address(ip, sizeof ip);
	say("The signal is %s, %d of 4 bars, and mobile data is %s.", how[m.bars > 4 ? 4 : m.bars < 0 ? 0 : m.bars], m.bars, off ? "not connected" : "connected");
	show("Network: %s", m.oper);
	if (!off) show("Address: %s", ip);
}
static void centre_answer(int e, const char *reply)
{
	if (e == -EDESTADDRREQ) say("No command centre is set up.");
	else if (e) say("I can't reach the command centre: %s.", strerror(-e));
	else if (!strcmp(reply, "received.")) say("%s", ANY("Done. They have it.", "Sent. The command centre has it.", "It's with the command centre."));
	else say("Sent. The command centre says: %s", reply);
}
static int look(void)
{
	int e = camera_grab(photo);
	if (e) { fail("Camera", e); return e; }
	hud.photo = photo;
	now.have_photo = 1; now.jpeg_len = 0; now.photo_path[0] = 0;
	return 0;
}
static void c_look(char *arg) { (void)arg; if (!look()) say("%s", ANY("This is what I see.", "Here you are.", "Here is the view.")); }
static void c_find(char *arg)
{
	for (char *p = arg; *p; p++) *p = tolower((unsigned char)*p);
	char *w = strtok(arg, " ,.?!");
	while (w && !npu_colour_known(w)) w = strtok(NULL, " ,.?!");
	if (!w) { say("I find things by colour. Is it red, green, blue or yellow?"); ask(COLOUR); return; }
	snprintf(now.last_arg, sizeof now.last_arg, "%s", w);
	if (look()) return;
	int r = npu_find_colour(photo, w, hud.box);
	if (r < 0) { fail("NPU", r); return; }
	if (!r) { say("I see nothing %s right now. Turn your head a little and say again.", w); return; }
	hud.boxes = 1; snprintf(hud.tag, sizeof hud.tag, "%s", w);
	int cx = (hud.box[0].x0 + hud.box[0].x1) / 2;
	say("There is something %s %s.", w, cx < CAM_W / 3 ? "on the left" : cx > CAM_W * 2 / 3 ? "on the right" : "straight ahead");
}
static void c_person(char *arg)
{
	static const char *const where[3] = { "on the left", "straight ahead", "on the right" };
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
static int pack(void)				/* the picture as a file in memory */
{
	if (!now.have_photo) return -ENOENT;
	if (!now.jpeg_len) now.jpeg_len = image_jpeg(photo, CAM_W, CAM_H, 85, jpeg, sizeof jpeg);
	return now.jpeg_len;
}
static void c_photo(char *arg)
{
	char path[64]; int n = 1, f = -1; (void)arg;
	if (look()) return;
	int len = pack();
	if (len < 0) { now.jpeg_len = 0; fail("Image block", len); return; }
	do snprintf(path, sizeof path, DATA "/photos/photo%03d.jpg", n);
	while ((f = open(path, O_WRONLY | O_CREAT | O_EXCL, 0644)) < 0 && errno == EEXIST && ++n < 1000);
	if (f < 0) { fail("Could not save", -errno); return; }
	int ok = write(f, jpeg, len) == (ssize_t)len && !fsync(f);
	int e = errno;
	close(f);
	if (!ok) { unlink(path); fail("Could not save", -e); return; }
	strcpy(now.photo_path, path);
	say("%s", ANY("Got it. It's saved.", "Done, the photo is saved.", "Nice shot. I saved it."));
	show("%s, %d KB", path, (len + 1023) / 1024);
}
static void send_photo(void)
{
	char r[120];
	hud.photo = photo;
	int len = pack();
	if (len < 0) { now.jpeg_len = 0; fail("Image block", len); return; }
	centre_answer(centre_post("/photo", "image/jpeg", jpeg, len, r, sizeof r), r);
}
/* "send it" means the picture that is there; "send a photo" takes a new one first */
static void c_send(char *arg)
{
	if (!(now.have_photo && (!arg || has(arg, "it that this last")) && now.last)) { if (look()) return; } else hud.photo = photo;
	say("%s", ANY("Shall I send this picture to the command centre?", "This one to the command centre?"));
	ask_yes(send_photo);
}
static int notes_each(int i, char *l, size_t n)
{
	int ok = 0;
	FILE *f = fopen(DATA "/notes.txt", "r");
	while (f && (ok = fgets(l, n, f) != NULL) && i--);
	if (f) fclose(f);
	l[ok ? strcspn(l, "\n") : 0] = 0;
	return ok;
}
static void c_notes(char *arg)
{
	char l[200], y[200]; int n = 0; struct timer t;
	while (notes_each(n, l, sizeof l)) n++;
	int late = arg && has(arg, "timer timers alarm alarms reminder reminders"), any = timer_get(0, &t);
	if (!n && !any) { say("%s", ANY("You have no notes yet. Say, remember that, and I'll keep it.", "Nothing yet. Tell me what to remember.")); return; }
	if (n && !(late && any)) {
		say(n == 1 ? "You have one note." : "You have %d notes.", n);
		for (int i = n > 5 ? n - 5 : 0; i < n && notes_each(i, l, sizeof l); i++) { to_you(l, y, sizeof y); say("%s.", y); }
	}
	for (int i = 0; timer_get(i, &t) && i < 3; i++) {
		char d[60]; say_duration(t.due > uptime() ? t.due - uptime() : 1, d, sizeof d); to_you(t.what, y, sizeof y);
		if (t.what[0]) say("In %s I remind you to %s.", d, y); else say("A timer has %s left.", d);
	}
}
static void c_status(char *arg)
{
	struct utsname u; struct timespec t; struct statvfs v; struct stat a, b; long kb = 0; char l[80], up[60]; int bad = 0; (void)arg;
	uname(&u);
	clock_gettime(CLOCK_BOOTTIME, &t);
	FILE *f = fopen("/proc/meminfo", "r");
	while (f && fgets(l, sizeof l, f)) if (sscanf(l, "MemAvailable: %ld", &kb) == 1) break;
	if (f) fclose(f);
#ifndef AURORA_EMULATOR
	int s = motion_sensor();
	if (s) { bad++; say("The motion sensor does not answer: %s.", strerror(-s)); }
#endif
	int e = npu_selftest();
	if (e) { bad++; if (e < 0) say("The AI engine has a problem: %s.", strerror(-e)); else say("The AI engine gave %d wrong results in its self test.", e); }
	int storage = !stat("/", &a) && !stat(DATA, &b) && a.st_dev != b.st_dev && !statvfs(DATA, &v);
	if (!storage) { bad++; say("I have no storage, so notes and photos are lost when I go off."); }
	say_duration(t.tv_sec > 59 ? t.tv_sec / 60 * 60 : t.tv_sec, up, sizeof up);
	if (bad) say("Everything else works. I've been on for %s.", up); else say("%s I've been on for %s.", ANY("I'm fine, everything works.", "All systems are working."), up);
	show("Aurora OS, Linux %s on %s", u.release, u.machine);
	show("Memory: %ld MB free", kb / 1024);
	if (storage) show("Storage: %lu KB free", (unsigned long)(v.f_bavail * v.f_frsize / 1024));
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
static void go_off(void)
{
	say("%s", wearer[0] ? "Goodbye. Take care." : "Goodbye.");
	fflush(stdout); hud_draw(&hud); voice_say("Goodbye.");
	for (int i = 0; i < 40 && voice_speaking(); i++) usleep(100000);
#ifndef AURORA_HOST
	kill(1, SIGTERM); pause();
#endif
}
static void c_off(char *arg) { (void)arg; say("%s", ANY("Shall I switch off?", "Do you want me to switch the glasses off?")); ask_yes(go_off); }
static void c_text(char *arg); static void c_report(char *arg); static void c_note(char *arg); static void c_help(char *arg);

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

/* ---------------------------------------------------------------- messages, reports, notes */
static const char *of(const char *who)			/* "brother" -> "your brother", "maria" -> "Maria" */
{
	static char t[40];
	if (is_number(who, strlen(who))) return who;
	if (has(who, "mother father brother sister wife husband son daughter boss friend neighbour neighbor driver colleague uncle aunt cousin grandma grandpa partner doctor")) snprintf(t, sizeof t, "your %.31s", who);
	else { snprintf(t, sizeof t, "%.31s", who); t[0] = toupper((unsigned char)t[0]); }
	return t;
}
static void send_text(void)
{
	int e = modem_sms(now.number, now.message);
	if (e == -EINVAL) say("That message is too long for one text. Say it shorter?");
	else if (e) say("It was not sent: %s.", strerror(-e)); else say("%s", ANY("Sent.", "Done, it's sent.", "Your message is on its way."));
	now.draft = NONE;
}
static void send_report(void)
{
	char r[120];
	centre_answer(centre_post("/report", "text/plain", now.message, strlen(now.message), r, sizeof r), r);
	now.draft = NONE;
}
static void save_note(void)
{
	char y[200];
	FILE *f = fopen(DATA "/notes.txt", "a");
	int bad = !f || fprintf(f, "%s\n", now.message) < 0 || fflush(f) || fsync(fileno(f));
	int e = errno;
	if (f) fclose(f);
	now.draft = NONE;
	if (bad) { fail("Could not save the note", -e); return; }
	to_you(now.message, y, sizeof y);
	say("%s %s.", ANY("I'll remember:", "Noted:", "Okay, I'll keep that:"), y);
}
/* Asks for the next thing a message needs; when it has all, asks for the "yes". */
static void compose(void)
{
	if (now.draft == TEXT && !now.person[0] && !now.number[0]) { say("%s", ANY("Who should I text?", "Who is it for?")); ask(WHO); return; }
	if (now.draft == TEXT && !now.number[0] && !contact_get(now.person, now.number, sizeof now.number)) {
		say("I don't have a number for %s yet. What is it?", of(now.person)); ask(NUMBER); return;
	}
	if (!now.message[0]) {
		if (now.draft == TEXT) say("What should I tell %s?", of(now.person[0] ? now.person : now.number));
		else if (now.draft == REPORT) say("What should I tell the command centre?"); else say("%s", ANY("What should I remember?", "Sure. What is it?"));
		ask(MESSAGE); return;
	}
	if (now.draft == NOTE) { save_note(); return; }
	if (now.draft == TEXT) snprintf(now.friend_, sizeof now.friend_, "%s", now.person[0] ? now.person : now.number);
	say("To %s: \"%s\". %s", now.draft == TEXT ? of(now.friend_) : "the command centre", now.message, ANY("Shall I send it?", "Send it?", "Is that right?"));
	ask_yes(now.draft == TEXT ? send_text : send_report);
}
static void draft(enum draft_kind k, const char *person, const char *number, const char *message)
{
	now.draft = k;
	snprintf(now.person, sizeof now.person, "%s", person); snprintf(now.number, sizeof now.number, "%s", number);
	snprintf(now.message, sizeof now.message, "%s", message);
	compose();
}
static void c_report(char *arg) { draft(REPORT, "", "", arg); }
static void c_note(char *arg) { draft(NOTE, "", "", arg); }
static void c_text(char *arg)				/* "555123 message" */
{
	size_t n = strcspn(arg, " "); char num[24];
	if (!n || !is_number(arg, n) || n >= sizeof num) { draft(TEXT, "", "", ""); return; }
	snprintf(num, sizeof num, "%.*s", (int)n, arg);
	draft(TEXT, "", num, arg + n + strspn(arg + n, " "));
}

/* ---------------------------------------------------------------- timers and reminders */
static void set_timer(long s)
{
	char d[60], y[140];
	if (s < 1 || s > 7 * 86400) { say("I can wait from one second up to a week."); return; }
	if (timer_add(s, now.remind)) { say("I already have sixteen timers running. Cancel one first."); return; }
	int t = minutes_now();
	if (s >= 2700 && t >= 0) { char c[40]; say_clock((t + (s + 30) / 60) % 1440, c, sizeof c); snprintf(d, sizeof d, "at %s", c); }
	else { char c[40]; say_duration(s, c, sizeof c); snprintf(d, sizeof d, "in %s", c); }
	to_you(now.remind, y, sizeof y);
	if (y[0]) say("%s %s I'll remind you to %s.", ANY("Okay,", "Sure,", "All right,"), d, y); else say("%s I'll tell you %s.", ANY("Okay,", "Sure,"), d);
	now.remind[0] = 0;
}
/* Cuts the time and the words of asking out of the line; what is left is what to remind of. */
static void remind_text(const char *line, const char *from, const char *to)
{
	char t[256]; const char *p;
	snprintf(t, sizeof t, "%.*s%s", from ? (int)(from - line) : (int)strlen(line), line, from ? to : "");
	tidy(t, t, sizeof t);
	now.remind[0] = 0;
	for (p = t; *p; p = skip_words(p, 1)) if (!strncasecmp(p, "remind me", 9)) break;
	if (!*p) for (p = t; *p; p = skip_words(p, 1)) if (!strncasecmp(p, "reminder", 8) || !strncasecmp(p, "alarm", 5)) break;
	if (!*p) return;
	p = skip_words(p, !strncasecmp(p, "remind me", 9) ? 2 : 1);
	while (*p && (!strncasecmp(p, "to ", 3) || !strncasecmp(p, "that ", 5) || !strncasecmp(p, "about ", 6) || !strncasecmp(p, "for ", 4) || !strncasecmp(p, "saying ", 7))) p = skip_words(p, 1);
	if (!has(p, "please") || word_count(p) > 1) snprintf(now.remind, sizeof now.remind, "%.119s", p);
	size_t n = strlen(now.remind);
	if (n > 7 && !strcasecmp(now.remind + n - 7, " please")) now.remind[n - 7] = 0;
}
static void save_reminder_as_note(void) { draft(NOTE, "", "", now.remind); }
static void timer_line(const char *line)
{
	const char *from = NULL, *to = NULL; struct timer t; char d[60], y[140];

	if (has(line, "left longer") || (has(line, "how what which show list any") && has(line, "timer timers alarm alarms") && !has(line, "set start"))) {
		if (!timer_get(0, &t)) { say("No timer is running."); return; }
		c_notes((char *)"timers"); return;
	}
	if (has(line, "cancel stop delete remove") && !has(line, "remind")) {
		if (timer_clear()) say("The timer is off."); else say("No timer is running.");
		return;
	}
	long s = time_ahead(line, minutes_now(), &from, &to);
	remind_text(line, from, to);
	if (s > 0) { set_timer(s); return; }
	if (s < 0) { say("I don't know the time of day yet. Tell me how long instead, like, in ten minutes."); ask(WHEN); return; }
	to_you(now.remind, y, sizeof y); (void)d;
	if (y[0]) say("When should I remind you to %s?", y); else say("For how long?");
	ask(WHEN);
}

/* ---------------------------------------------------------------- deleting */
static void delete_photo(void)
{
	if (unlink(now.photo_path)) fail("Could not delete it", -errno); else say("The photo is gone.");
	now.photo_path[0] = 0;
}
static void delete_notes(void) { if (unlink(DATA "/notes.txt") && errno != ENOENT) fail("Could not delete them", -errno); else say("All notes are gone."); }
static void delete_note(void)				/* the last one */
{
	FILE *f = fopen(DATA "/notes.txt", "r+"); long at = 0, last = 0; char l[256];
	if (f) { while (at = ftell(f), fgets(l, sizeof l, f)) last = at; }
	if (!f || fflush(f) || ftruncate(fileno(f), last)) fail("Could not delete it", -errno); else say("It's gone.");
	if (f) fclose(f);
}
static void delete_line(const char *line)
{
	char l[200], y[200]; int n = 0;
	int pic = has(line, "photo photos picture pictures image shot") || (!has(line, "note notes") && now.photo_path[0] && now.last && now.last->run == c_photo);
	if (pic) {
		if (has(line, "all every photos pictures")) { say("I delete photos one at a time, and only the one you just took."); return; }
		if (!now.photo_path[0]) { say("There is no photo that I just saved."); return; }
		say("Shall I delete the photo I just saved?"); ask_yes(delete_photo); return;
	}
	while (notes_each(n, l, sizeof l)) n++;
	if (!n) { say("There is nothing to delete, you have no notes."); return; }
	if (has(line, "all every notes")) { if (n == 1) say("Shall I delete your only note?"); else say("Shall I delete all %d notes?", n); ask_yes(delete_notes); return; }
	notes_each(n - 1, l, sizeof l); to_you(l, y, sizeof y);
	say("Your last note is: %s. Shall I delete it?", y); ask_yes(delete_note);
}

/* ---------------------------------------------------------------- apps */
static void app_line(const char *t, int aloud) { put(t, aloud); }
static void app_after(int r)				/* what the app's last answer means for the conversation */
{
	if (r == 1) { ask(APP); snprintf(hud.left, sizeof hud.left, "AURORA  |  %.27s", now.app.app->name); return; }
	strcpy(hud.left, "AURORA");
	if (r < 0) say("%s stopped working, sorry.", now.app.app->name);
	else if (!spoken[0]) say("%s", ANY("Done.", "Okay."));
}
static void app_run(void) { app_after(app_start(now.app.app, now.app.can, app_line)); }
static void app_go(void)				/* asks for the next blank, then for the "yes", then starts it */
{
	struct app_param *p = app_missing(now.app.can); char q[300];
	if (p) { for (int i = 0; i < p->choices; i++) speech_expect(p->choice[i], 1); say("%s", p->ask); ask(BLANK); return; }
	if (now.app.can->risk != APP_SENSITIVE) { app_run(); return; }
	app_question(now.app.can, q, sizeof q);
	say("%s: %s%s", now.app.app->name, q, q[0] && strchr(".?!", q[strlen(q) - 1]) ? "" : "?");
	ask_yes(app_run);
}

static void c_help(char *arg)
{
	(void)arg;
	say("%s", ANY("You can just talk to me. For example: take a photo and send it to the command centre. Or: remind me in ten minutes to call home.",
		"I can see, remember and pass things on. Try: is anyone there? Or: where is my red cup? Or: text my brother.",
		"Ask me for the time, a photo, a note, a timer, or a message to someone. Or just talk to me."));
	char l[200] = ""; struct app *a;
	for (int i = 0; (a = app_number(i)) && strlen(l) < 120; i++) { if (i) strcat(l, ", "); strcat(l, a->name); }
	if (l[0]) say("Your apps are %s.", l);
}

/* ---------------------------------------------------------------- understanding */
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
/* What only looks something up does no harm when it was not meant: no question first. */
#define HARMLESS	0.60f
/* An app's action must be this close to one of its example sentences; a shared word adds 0.15. */
#define APP_SURE	0.85f
#define APP_MAYBE	0.72f

static struct lang said;			/* what the model made of the line */
static int have_model;
static const struct cap *by_name(const char *intent);
static void text_line(char *line);

/* Sentences that begin with the words of asking for a message, a note or a reminder need no model:
 * what follows is free text, and a model could take "tell john to stop the timer" for a timer. */
static char *begins(char *p, const char *const *lead)
{
	for (; *lead; lead++) { size_t n = strlen(*lead); if (!strncasecmp(p, *lead, n) && (!p[n] || p[n] == ' ')) return p + n + (p[n] == ' '); }
	return NULL;
}
static int plain_lead(char *line)
{
	static const char *const polite[] = { "please", "can you", "could you", "would you", "will you", "i want you to", "i want to", "i need you to", "i need to", "i'd like to", "i would like to", "let me", "now", "and", "then", "also", NULL };
	static const char *const note[] = { "remember that", "make a note that", "make a note", "take a note that", "take a note", "note that", "write down that", "write down", "note down that", "note down", "jot down that", "jot down", "keep in mind that", "don't forget that", "don't forget", "don't let me forget", "save a note that", "save a note", "add a note that", "add a note", NULL };
	static const char *const message[] = { "tell", "text", "message", "ask", "inform", "send a text to", "send a message to", "write a text to", "write a message to", "write to", "let", "reply to", "answer", NULL };
	static const char *const remind[] = { "remind me", NULL };
	char *p = line, *q, who[32]; const char *rest;

	for (int i = 0; i < 3 && (q = begins(p, polite)) && *q; i++) p = q;
	if (begins(p, remind)) { now.last = NULL; now.last_talk = 0; timer_line(p); return 1; }
	if ((q = begins(p, note)) && !has(q, "this it down everything") ) { now.last = NULL; now.last_talk = 0; if (!strncasecmp(q, "to ", 3)) q += 3; draft(NOTE, "", "", q); return 1; }
	if ((q = begins(p, message)) && a_person(p, who, sizeof who, &rest) && rest > q && word_count(q) - word_count(rest) <= 2 && !has(who, "command base headquarters hq control dispatch centre center office operator team everyone joke story time date photo picture") && (strncasecmp(p, "let ", 4) || !strncasecmp(rest, "know", 4))) {
		now.last = by_name("text"); now.last_talk = 0; text_line(p); return 1;
	}
	return 0;
}

static const struct cap *by_name(const char *intent)
{
	for (int i = 0; i < NCAPS; i++) if (caps[i].intent && !strcmp(caps[i].intent, intent)) return &caps[i];
	return NULL;
}
static int means(const char *intent, float sure) { return have_model && !strcmp(said.intent, intent) && said.sure >= sure; }

/* A command in its exact words: the whole line is a keyword or a help text, or it begins
 * with the word of a command that takes a message, a number or a colour. */
static const struct cap *exact(char *line, char **arg)
{
	size_t n = strcspn(line, " ");
	char w[24];

	*arg = line + n + strspn(line + n, " ");
	for (int i = 0; i < NCAPS; i++) if (!strcasecmp(line, caps[i].help)) { *arg = line + strlen(line); if (caps[i].run == c_find) *arg = line + 5; return &caps[i]; }
	if (!n || n >= sizeof w) return NULL;
	for (size_t i = 0; i <= n; i++) w[i] = i < n ? tolower((unsigned char)line[i]) : 0;
	for (int i = 0; i < NCAPS; i++) {
		const struct cap *c = &caps[i];
		if (!has_word(c->words, w, n)) continue;
		if (!**arg) return c;
		if (c->run == c_text) return is_number(*arg, strcspn(*arg, " ")) ? c : NULL;
		if (c->run == c_note || c->run == c_report) {
			if (!strncasecmp(*arg, "to self ", 8)) *arg += 8;
			if (!strncasecmp(*arg, "that ", 5)) *arg += 5;
			return !strcasecmp(*arg, "this") || !strcasecmp(*arg, "that") ? NULL : c;
		}
		if (c->run == c_find && npu_colour_known(*arg)) return c;
	}
	return NULL;
}

/* Only a clear "yes" counts as one: the word must be there, and nothing that speaks against it. */
static int yes_no(const char *l)
{
	if (has(l, "no nope nah not don't never cancel stop wait negative wrong incorrect forget never_mind nevermind hold_on leave_it")) return 0;
	if (word_count(l) <= 7 && has(l, "yes yeah yep yup sure ok okay correct right confirm confirmed affirmative absolutely definitely certainly of_course go_ahead do_it do_that do_so send_it send_that send please_do exactly alright fine perfect yes_please sounds_good")) return 1;
	return -1;
}
static int stops(const char *l)
{
	return has(l, "cancel never_mind nevermind forget_it forget_about_it forget_that leave_it drop_it abort") || (word_count(l) <= 3 && has(l, "stop enough nothing quit exit")) || (means("cancel", SURE) && word_count(l) <= 6);
}
/* "no, say I'm on my way", "make it half past five", "change it to ...": the new wording */
#define SMALL "no nope now wait actually sorry not ok okay yes please and but"	/* "now": how "no" is often heard */
static const char *correction(const char *l)
{
	static const char *const lead[] = { "change it to ", "change that to ", "change the message to ", "make it ", "instead say ", "rather say ", "better say ", "please say ", "say ", "write ", "i meant ", "i said ", "it should say ", "it should be ", "tell him ", "tell her ", "tell them ", "add that ", "add " };
	const char *p = l;
	while (*p && has(p, SMALL) && strcspn(p, " ") <= 8) {
		char w[12]; snprintf(w, sizeof w, "%.*s", (int)(strcspn(p, " ,") < 11 ? strcspn(p, " ,") : 11), p);
		if (!has(SMALL, w)) break;
		for (char *c = w; *c; c++) *c = tolower((unsigned char)*c);
		if (!has(w, SMALL)) break;
		p = skip_words(p, 1);
	}
	for (size_t i = 0; i < sizeof lead / sizeof *lead; i++) if (!strncasecmp(p, lead[i], strlen(lead[i]))) { p += strlen(lead[i]); if (!strncasecmp(p, "that ", 5) && word_count(p) > 2) p += 5; return *p ? p : NULL; }
	return NULL;
}

static void text_line(char *line)			/* all ways to ask for a text message */
{
	char who[32] = "", num[24] = ""; const char *rest = line, *m = NULL;

	for (const char *p = line; *p; p = skip_words(p, 1)) {
		size_t n = strcspn(p, " ");
		if (is_number(p, n) && n < sizeof num) { while (strchr(",.:;", p[n - 1])) n--; snprintf(num, sizeof num, "%.*s", (int)n, p); rest = skip_words(p, 1); break; }
	}
	int same = now.friend_[0] && has(line, "tell_him tell_her tell_them text_him text_her text_them let_him let_her let_them ask_him ask_her message_him message_her message_them");
	if (!num[0] && (same || !a_person(line, who, sizeof who, &rest)) && now.friend_[0] && has(line, "him her them back reply answer")) {
		snprintf(who, sizeof who, "%s", now.friend_);
		for (const char *p = line; *p; p = skip_words(p, 1)) if (has(p, "him her them back reply answer")) rest = skip_words(p, 1);	/* ends behind the last */
	}
	if (is_number(who, strlen(who))) { strcpy(num, who); who[0] = 0; }
	/* The message: behind the words that lead to it. The model finds it, and it goes on to the end of the line. */
	static const char *const lead[] = { "know that ", "know ", "saying that ", "saying ", "that says ", "and say that ", "and say ", "and tell him ", "and tell her ", "to say that ", "to say ", "say that ", "with the message ", "that " };
	m = rest;
	for (size_t i = 0; i < sizeof lead / sizeof *lead; i++) if (!strncasecmp(m, lead[i], strlen(lead[i]))) { m += strlen(lead[i]); break; }
	if (!num[0] && !who[0]) m = said.from ? said.from : "";
	else if (!strncasecmp(m, "if ", 3) || !strncasecmp(m, "whether ", 8)) m = "";	/* a question needs the wearer's own words */
	draft(TEXT, who, num, m);
}

static void run_cap(const struct cap *c, char *arg)
{
	now.last = c; now.last_talk = 0;
	snprintf(now.last_arg, sizeof now.last_arg, "%.199s", arg);
	c->run(arg);
}
static void do_intent(char *line);

/* "do that again": the same once more */
static void again(const char *line)
{
	int redo = has(line, "do try another one_more") && !has(line, "say repeat");
	if (now.last_talk && has("joke fact coin", now.intent)) redo = 1;
	else if (now.last && !has(line, "say repeat what said hear catch") && (now.last->run == c_look || now.last->run == c_person || now.last->run == c_find || now.last->run == c_photo || now.last->run == c_signal)) redo = 1;
	if (redo && now.last_talk) { const char *t = small_talk(now.intent, line); if (t) { say("%s", t); return; } }
	if (redo && now.last) { char a[200]; strcpy(a, now.last_arg); run_cap(now.last, a); return; }
	if (said_last[0]) say("%s", said_last); else say("I haven't said anything yet.");
}
static void volume(const char *l)
{
	static int loud, slow;
	if (has(l, "mute silent")) loud = -2;
	else if (has(l, "normal normally unmute")) loud = slow = 0;
	else if (has(l, "can't hear hardly louder up higher too_quiet too_low more_loudly increase raise boost")) { if (loud < 2) loud++; }
	else if (has(l, "slower slowly too_fast so_fast")) { if (slow < 2) slow++; }
	else if (has(l, "faster too_slow too_slowly quicker")) { if (slow > -2) slow--; }
	else if (loud > -2) loud--;
	voice_style(loud, slow);
	say("%s", ANY("Is this better?", "Okay, like this?", "How is this?"));
}
static void lost(const char *l)				/* nothing fits */
{
	now.lost++;
	if (has(l, "kill_myself want_to_die suicide end_my_life hurt_myself don't_want_to_live")) {
		say("I'm really sorry that you feel this way. Please talk to someone right now: someone you trust, or your local emergency number. Shall I text someone for you?");
		now.draft = TEXT; now.person[0] = now.number[0] = now.message[0] = 0; ask_yes(compose); return;
	}
	if (has(l, "call phone ring dial") && word_count(l) < 6) { say("I can't make calls yet, but I can send a text. Say, text, and the name."); return; }
	if (has(l, "weather rain forecast sunny temperature")) { say("I can't look up the weather. I only know what's here on the glasses."); return; }
	if (has(l, "music song radio play")) { say("I can't play music yet."); return; }
	if (now.lost == 2) { say("I still don't get it, sorry. I can take photos, look for people or colours, keep notes, set timers and send messages."); return; }
	if (now.lost > 2) { say("%s", ANY("I'm not following. Say help, and I'll give you some examples.", "That one is beyond me. Would you try it in other words?")); return; }
	if (has(l, "who what when where why how which whose is are does do did was were"))
		say("%s", ANY("I don't know that one. I know these glasses, not the whole world.", "I can't answer that here. I work without the internet.", "That's outside what I know, sorry."));
	else say("%s", ANY("I'm not sure what you mean. Could you say it another way?", "Sorry, I didn't get that. What would you like me to do?"));
}

static void name_line(const char *line)
{
	char n[32];
	if (!a_name(line, n, sizeof n)) { say("What should I call you?"); ask(WEARER); return; }
	int e = wearer_save(n);
	if (e) fail("I can't save that", e); else say("%s", ({ static char t[80]; snprintf(t, sizeof t, ANY("Nice to meet you, %s.", "Okay, %s it is.", "Hello, %s. I'll remember that."), n); t; }));
}

static char other_line[256];	/* what a doubtful guess would do */
static void do_other(void) { strcpy(said.intent, now.intent); do_intent(other_line); }

/* Does what the model picked: said.intent. */
static void do_intent(char *line)
{
	const struct cap *c = by_name(said.intent); char room[256]; const char *t;

	if (c && c->run == c_look) {		/* "is someone over there" taken for "look": people are in the picture too */
		char *a; const struct cap *k = match(line, &a);
		if (k && k->run == c_person) c = k;
	}
	if (c && c->run == c_text) { now.last = c; now.last_talk = 0; text_line(line); }
	else if (c && c->run == c_note && !strncasecmp(line, "remind me", 9)) timer_line(line);
	else if (c && (c->run == c_note || c->run == c_report)) {
		snprintf(room, sizeof room, "%.*s", said.from ? (int)(said.to - said.from) : 0, said.from ? said.from : "");
		run_cap(c, room);
	} else if (c) { snprintf(room, sizeof room, "%s", line); run_cap(c, room); }
	else if (!strcmp(said.intent, "timer")) timer_line(line);
	else if (!strcmp(said.intent, "delete")) delete_line(line);
	else if (!strcmp(said.intent, "myname")) name_line(line);
	else if (!strcmp(said.intent, "volume")) volume(line);
	else if (!strcmp(said.intent, "again")) again(line);
	else if (!strcmp(said.intent, "yes")) say("%s", ANY("Good. What next?", "All right. What can I do?"));
	else if (!strcmp(said.intent, "no")) say("%s", ANY("Okay.", "All right, I'll wait."));
	else if (!strcmp(said.intent, "cancel")) { if (has(line, "timer alarm reminder")) timer_line(line); else say("%s", ANY("Okay.", "All right.")); }
	else if ((t = small_talk(said.intent, line))) {
		say("%s", t); now.last_talk = 1; strcpy(now.intent, said.intent);
		if (!strcmp(said.intent, "whoami") && !wearer[0]) ask(WEARER);
		if (!strcmp(said.intent, "feel") && has(line, "hurt hurts hurting injured bleeding sick aches pain")) {
			draft(REPORT, "", "", line);
		}
	} else lost(line);
}
static const char *about(const char *intent)		/* for "do you mean ...?" */
{
	static const char *const names[][2] = { { "text", "a text message" }, { "report", "a message to the command centre" }, { "send", "a photo for the command centre" }, { "note", "a note" },
		{ "notes", "your notes" }, { "find", "finding a colour" }, { "person", "looking for people" }, { "photo", "taking a photo" }, { "look", "the camera view" }, { "signal", "the mobile signal" },
		{ "time", "the time" }, { "status", "a system check" }, { "off", "switching off" }, { "help", "what I can do" }, { "timer", "a timer" }, { "delete", "deleting something" } };
	for (size_t i = 0; i < sizeof names / sizeof *names; i++) if (!strcmp(names[i][0], intent)) return names[i][1];
	return NULL;
}

/* One part of a line, nothing is being waited for. */
static void understand(char *line)
{
	char *arg = line; const struct cap *c; struct timespec a, b; struct app_pick app;
	const char *k = now.last ? now.last->intent : NULL;

	clock_gettime(CLOCK_MONOTONIC, &a);
	have_model = !lang_read(line, &said);
	if (!have_model) { said.intent[0] = 0; said.sure = 0; said.from = said.to = NULL; }
	clock_gettime(CLOCK_MONOTONIC, &b);
	if (have_model) printf("[%s, %d %% sure, %ld ms]\n", said.intent, (int)(said.sure * 100), (b.tv_sec - a.tv_sec) * 1000 + (b.tv_nsec - a.tv_nsec) / 1000000);

	if (word_count(line) <= 4 && has(line, "goodbye bye good_night") && said.sure < SURE) { strcpy(said.intent, "bye"); said.sure = 1; }

	/* pointing back */
	if (now.last_talk && word_count(line) <= 3 && has(line, "another more again")) { now.lost = 0; again("do another"); return; }
	if (k && now.last->run == c_find && word_count(line) <= 7 && has(line, COLOURS) && !means("find", .5f) && !has(line, "note remember tell text")) { now.lost = 0; char t[200]; strcpy(t, line); run_cap(now.last, t); return; }
	if (now.have_photo && now.last && word_count(line) <= 9 && has(line, "send share forward show") && has(line, "it that this") && !has(line, "text note")) { now.lost = 0; now.last = by_name("send"); c_send(line); return; }
	if (now.draft && has(line, "send") && has(line, "it that") && word_count(line) <= 4) { compose(); return; }	/* it was turned down a moment ago */
	if (now.friend_[0] && word_count(line) > 2 && has(line, "tell_him tell_her tell_them text_him text_her text_them message_him message_her message_them let_him let_her let_them ask_him ask_her reply answer_him answer_her write_back")) { now.lost = 0; now.last = by_name("text"); text_line(line); return; }

	if (plain_lead(line)) { now.lost = 0; return; }
	/* the model is not sure, but the line holds the word of the very action that it leans to */
	if (said.sure >= .35f && said.sure < SURE && (c = by_name(said.intent)) && c->risk != SENSITIVE && match(line, &arg) == c) said.sure = SURE;
	c = exact(line, &arg);
	if (c && !(c->run == c_text && *arg && have_model)) { now.lost = 0; run_cap(c, arg); return; }
	/* an app whose example fits word for word comes first, except before what leaves the glasses or ends them */
	int guarded = (c = by_name(said.intent)) && c->risk == SENSITIVE && said.sure >= SURE;
	if (apps_match(line, have_model ? &said : NULL, &app) &&
	    ((app.exact && !guarded) || (app.sure >= APP_SURE && (said.sure < SURE || means("none", 0) || app.sure > 1.1f) && !guarded))) { now.lost = 0; now.app = app; now.last = NULL; app_go(); return; }
	if (!have_model) { if ((c = match(line, &arg))) { now.lost = 0; if (c->run == c_text && !is_number(arg, strcspn(arg, " "))) text_line(line); else run_cap(c, arg); } else lost(line); return; }
	if (app.sure >= APP_MAYBE && (means("none", 0) || said.sure < MAYBE)) {
		now.lost = 0; now.app = app; say("Is this for %s: %s?", app.app->name, app.can->title); ask_yes(app_go); return;
	}
	if (means("none", 0) || said.sure < MAYBE) { lost(line); return; }
	now.lost = 0;
	if (said.sure < ((c = by_name(said.intent)) && c->risk == READ ? HARMLESS : SURE) && about(said.intent)) {
		say("Do you mean %s?", about(said.intent));
		snprintf(other_line, sizeof other_line, "%s", line);
		if (said.from) { said.from = other_line + (said.from - line); said.to = other_line + (said.to - line); }	/* kept for do_other */
		strcpy(now.intent, said.intent); ask_yes(do_other); return;
	}
	do_intent(line);
}

/* Is the line a clear new command, so that an open question is dropped? After a yes-or-no question
 * less is enough, because a command is neither. */
static int new_command(const char *line, float sure)
{
	if (!have_model || word_count(line) < 2) return 0;
	if (sure < SURE) {			/* begins with the word of a command, like "find something" */
		char w[24]; snprintf(w, sizeof w, "%.*s", (int)(strcspn(line, " ") < 23 ? strcspn(line, " ") : 23), line);
		if (has("find photo picture look text report send help", w)) return 1;
	}
	if (said.sure < sure) return 0;
	return !has("none yes no cancel again sorry myname praise insult feel", said.intent);
}
/* Read back digit by digit: one digit heard wrong, and a stranger gets the message. */
static void new_number(void)
{
	char d[50]; size_t k = 0;
	for (const char *c = now.number; *c && k < sizeof d - 2; c++) { if (k) d[k++] = ' '; d[k++] = *c; }
	d[k] = 0;
	int e = contact_set(now.person, now.number);
	if (!e) speech_expect(now.person, .7f);
	say("%s the number for %s: %s.", e ? "I can't save, but I have" : "I'll remember", of(now.person), d);
}
/* The answer to Aurora's question. Returns 0 if the line is something else. */
static int answered(char *line)
{
	enum wait w = now.wait; int yn = yes_no(line); const char *from, *to, *new_; char num[24];

	now.wait = NOTHING;
	have_model = !lang_read(line, &said);
	if (w == APP) {
		if (stops(line)) { app_stop(); strcpy(hud.left, "AURORA"); say("%s", ANY("Okay, we stop there.", "All right.")); return 1; }
		/* "what time is it" in the middle of a quiz: Aurora's own, if it is beyond doubt */
		if (have_model && said.sure >= .95f && word_count(line) > 2 && has("photo person time off report text send signal status", said.intent)) { app_stop(); strcpy(hud.left, "AURORA"); return 0; }
		app_after(app_answer(line, word_count(line) <= 5 ? yn : -1)); return 1;
	}
	if (w != MESSAGE && w != YES_NO && stops(line)) { now.draft = NONE; say("%s", ANY("Okay, never mind.", "All right, forgotten.")); return 1; }
	switch (w) {
	case YES_NO:
		if (now.draft == TEXT && now.person[0] && has(line, "number no wrong not")) for (const char *p = line; *p; p = skip_words(p, 1)) {
			size_t n = strcspn(p, " ");		/* "no, the number is ..." */
			if (is_number(p, n) && n < sizeof now.number) { snprintf(now.number, sizeof now.number, "%.*s", (int)n, p); new_number(); compose(); return 1; }
		}
		if (now.draft && (new_ = correction(line))) {
			if (!strncasecmp(new_, "to ", 3) && a_person(new_, now.person, sizeof now.person, &from)) { now.number[0] = 0; compose(); return 1; }
			if (has(line, "add") && !has(line, "instead change")) { size_t n = strlen(now.message); snprintf(now.message + n, sizeof now.message - n, ", %s", new_); }
			else snprintf(now.message, sizeof now.message, "%s", new_);
			compose(); return 1;
		}
		if (now.draft == TEXT && has(line, "instead not_him not_her wrong_person") && a_person(line, num, sizeof num, &from)) { strcpy(now.person, num); now.number[0] = 0; compose(); return 1; }
		if (now.draft && has(line, "change edit different reword rewrite") && yn != 1) { say("%s", ANY("What should it say?", "Okay. How should it go?")); ask(MESSAGE); return 1; }
		if (yn == 1 && !means("no", .6f) && !means("cancel", .6f)) { now.yes(); return 1; }
		if (yn == 0 || means("no", SURE) || stops(line)) {
			if (now.draft) say("%s", ANY("Okay, I won't send it. You can tell me what to change.", "Not sent. What should be different?")); else say("%s", ANY("Okay, I won't.", "All right, I'll leave it."));
			return 1;
		}
		if (new_command(line, .5f) || have_model == 0 || means("help", SURE)) { if (now.draft) say("Okay, your message is not sent."); now.draft = NONE; return 0; }
		if (now.tries++ == 0) { int n = now.tries; say("%s", ANY("Was that a yes or a no?", "Sorry, yes or no?")); now.wait = YES_NO; now.tries = n; return 1; }
		now.draft = NONE; say("I'll take that as a no."); return 1;
	case WHO:
		if (new_command(line, .9f) && !means("text", 0)) return 0;
		for (const char *p = line; *p; p = skip_words(p, 1)) if (is_number(p, strcspn(p, " "))) { snprintf(now.number, sizeof now.number, "%.*s", (int)strcspn(p, " "), p); compose(); return 1; }
		{ char t[220]; snprintf(t, sizeof t, "to %.200s", line); if (word_count(line) <= 4 && a_person(t, now.person, sizeof now.person, &from)) { compose(); return 1; } }
		say("Tell me a name, like, my brother, or a number."); if (!now.tries++) { now.wait = WHO; now.tries = 1; } else now.draft = NONE;
		return 1;
	case NUMBER:
		for (const char *p = line; *p; p = skip_words(p, 1)) {
			size_t n = strcspn(p, " ");
			if (is_number(p, n) && n < sizeof now.number) {
				snprintf(now.number, sizeof now.number, "%.*s", (int)n, p);
				new_number(); compose(); return 1;
			}
		}
		if (new_command(line, .9f) && !means("text", 0)) { now.draft = NONE; return 0; }
		if (now.tries++) { now.draft = NONE; say("I didn't get a number, so I leave the message."); return 1; }
		say("I need the number, digit by digit."); now.wait = NUMBER; return 1;
	case MESSAGE:
		if (stops(line) && word_count(line) <= 3) { now.draft = NONE; say("Okay, never mind."); return 1; }
		new_ = correction(line);		/* "say that I'm late" */
		snprintf(now.message, sizeof now.message, "%.199s", new_ ? new_ : !strncasecmp(line, "that ", 5) ? line + 5 : line);
		compose(); return 1;
	case WHEN: {
		char t[220]; long s = time_ahead(line, minutes_now(), &from, &to);
		if (!s) { snprintf(t, sizeof t, "at %.200s", line); s = time_ahead(t, minutes_now(), &from, &to); }
		if (s > 0) { set_timer(s); return 1; }
		if (now.remind[0] && (yn == 0 || has(line, "note just_remember no_time whenever don't_know"))) { save_reminder_as_note(); return 1; }
		if (new_command(line, .9f)) return 0;
		if (now.tries++) { if (now.remind[0]) save_reminder_as_note(); else say("Okay, no timer then."); return 1; }
		say("Say it like, in ten minutes, or, at half past six."); now.wait = WHEN; return 1; }
	case COLOUR:
		if (has(line, COLOURS)) { char t[200]; strcpy(t, line); run_cap(by_name("find"), t); return 1; }
		if (new_command(line, .9f)) return 0;
		say("I only know red, green, blue and yellow so far."); return 1;
	case WEARER: {
		char n[32];
		if (yn == 0) { say("That's fine."); return 1; }
		if ((have_model && said.sure >= .9f && by_name(said.intent)) || new_command(line, .9f)) return 0;
		if (means("hello", .5f) && word_count(line) < 3) return 0;
		if (!a_name(line, n, sizeof n)) return 0;
		name_line(line); return 1; }
	case BLANK: {
		struct app_param *p = app_missing(now.app.can);
		if (!p || app_fill(p, line)) { app_go(); return 1; }
		if (new_command(line, .9f)) return 0;
		if (now.tries++) { say("Let's leave it for now."); return 1; }
		if (p->choices) { char l[300] = ""; for (int i = 0; i < p->choices; i++) { if (i) strcat(l, i + 1 == p->choices ? " or " : ", "); strcat(l, p->choice[i]); } say("It can be %s.", l); }
		else say("%s", p->ask);
		now.wait = BLANK; return 1; }
	default: return 0;
	}
}

/* "take a photo and send it to base": two things in one breath, if both halves are clear commands */
static char *second_half(char *line)
{
	static const char *const join[] = { " and then ", " and ", " then " }; struct lang l;
	for (size_t i = 0; i < 3; i++) for (char *p = line; (p = strstr(p, join[i])); p++) {
		char first[256]; const struct cap *c;
		snprintf(first, sizeof first, "%.*s", (int)(p - line), line);
		char *rest = p + strlen(join[i]);
		if (lang_read(first, &l) || l.sure < SURE || !(c = by_name(l.intent)) || c->run == c_note || c->run == c_report || c->run == c_text || c->run == c_off) continue;
		if (!(now.have_photo || c->run == c_photo || c->run == c_look) || !has(rest, "send share it that")) { if (lang_read(rest, &l) || l.sure < SURE || !strcmp(l.intent, "none")) continue; }
		*p = 0; return rest;
	}
	return NULL;
}

static void converse(const char *heard)
{
	char line[256], *rest;

	tidy(heard, line, sizeof line);
	if (!line[0]) return;
	snprintf(hud.you, sizeof hud.you, "%.79s", line);
	voice_line('Y', line);
	hud.lines = 0; hud.photo = NULL; hud.boxes = 0;
	strcpy(said_last, spoken); spoken[0] = 0;
	if (now.wait && answered(line)) return;
	now.wait = NOTHING;
	if (has(line, "send") && now.draft) ; else now.draft = NONE;
	rest = second_half(line);
	understand(line);
	if (rest && !now.wait) understand(rest);
}

static void greet(void)
{
	int t = minutes_now();
	const char *hi = t < 0 ? "Hello" : t < 300 ? "Hello" : t < 720 ? "Good morning" : t < 1080 ? "Good afternoon" : "Good evening";
	if (wearer[0]) say("%s, %s. %s", hi, wearer, ANY("What can I do for you?", "I'm ready when you are."));
	else { say("%s. I'm Aurora. What should I call you?", hi); ask(WEARER); }
}
static void expect_words(void)				/* helps the recogniser with words it would not guess */
{
	static const char *const own[] = { "aurora", "hey aurora", "command centre", "text my brother", "take a photo", "headquarters", "remind me", "timer", "note" };
	char n[32];
	for (size_t i = 0; i < sizeof own / sizeof *own; i++) speech_expect(own[i], i < 2 ? 1.5f : .5f);
	for (int i = 0; i < 100 && contact_each(i, n, sizeof n); i++) speech_expect(n, .7f);
	if (wearer[0]) speech_expect(wearer, .7f);
	apps_expect();
}
static void finish(void)				/* the answer is complete */
{
	hud_draw(&hud);
	voice_line('R', spoken);
	voice_say(spoken);
	voice_state(now.wait ? "ask" : "done");
}

int main(void)
{
	char line[256]; long long talked = -100;

	setvbuf(stdout, NULL, _IOLBF, 0);
	umask(077);					/* notes, numbers and messages are nobody else's business, apps' least of all */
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
	wearer_load(); timers_load();
	printf("Apps: %d\n", apps_load());
	struct modem_info m; radio(&m);
	greet();
	int ears = voice_open();
	if (ears < 0) printf("No microphone and speaker: %s. Typing works.\n", strerror(-ears)); else expect_words();
	hud_draw(&hud);

	int keys = buttons_open();		/* -1 without buttons: poll() passes over it */
	for (;;) {
		struct pollfd in[3] = { { 0, POLLIN, 0 }, { keys, POLLIN, 0 }, { ears, POLLIN, 0 } };
		const char *press = NULL; struct voice_event v; struct timer t; int got = 0;
		if (radio(&m)) hud_draw(&hud);
		printf("aurora> "); fflush(stdout);
		do {
			if (!now.wait && timer_due(&t)) { got = 3; break; }
			if (!poll(in, 3, 1000)) { if (radio(&m)) hud_draw(&hud); continue; }
			if (in[1].revents) { press = button_line(keys, now.wait == YES_NO); got = press != NULL; }
			else if (in[2].revents && voice_event(&v)) {
				if (v.kind == VOICE_PARTIAL) { snprintf(hud.you, sizeof hud.you, "%.75s ...", v.text); hud_draw(&hud); }
				else if (v.kind == VOICE_LINK) { if (v.open) finish(); }
				else if (v.kind == VOICE_APPS) { printf("[apps: %d]\n", apps_load()); apps_expect(); }
				/* The microphone is always on: only what begins with "Aurora", or follows within ten seconds, is for her. */
				else if (v.open && !tidy(v.text, line, sizeof line) && !now.wait && uptime() - talked > 10) { printf("[not for me: %s]\n", v.text); hud.you[0] = 0; hud_draw(&hud); voice_state("listening"); }
				else got = 2;
			} else if (in[0].revents) got = 1;
		} while (!got);
		if (got == 3) {				/* Aurora speaks first */
			char y[140]; to_you(t.what, y, sizeof y);
			hud.lines = 0; hud.photo = NULL; hud.boxes = 0; hud.you[0] = 0; spoken[0] = 0;
			printf("\n");
			if (y[0]) say("%s%s%s. It's time to %s.", ANY("Excuse me", "Hey"), wearer[0] ? ", " : "", wearer, y); else say("%s%sYour time is up.", wearer, wearer[0] ? ", " : "");
			now.last = NULL; finish(); talked = uptime(); continue;
		}
		if (got == 2) { snprintf(line, sizeof line, "%s", v.text); printf("[%s] %s\n", v.kind == VOICE_HEARD ? "heard" : "typed", line); }
		else if (press) { snprintf(line, sizeof line, "%s", press); printf("[button] %s\n", line); }
		else if (!fgets(line, sizeof line, stdin)) return 0;	/* init starts a new one */
		voice_hush();
		converse(line);
		finish();
		talked = uptime() + (long long)strlen(spoken) / 15;	/* her own answer takes time too */
	}
}
