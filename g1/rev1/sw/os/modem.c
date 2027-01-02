/* The 5G modem is a separate chip. This talks to it with the standard AT
 * commands (3GPP TS 27.007 and 27.005) over /dev/ttyS1, so any module that
 * follows them works. Mobile data goes over the modem's USB network adapter,
 * see net.c; this file only opens the link. */
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <termios.h>
#include <time.h>
#include <unistd.h>
#include "aurora.h"

#ifndef MODEM
#define MODEM "/dev/ttyS1"
#endif
static int fd = -1;
static char reply[512];

static long now_ms(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return t.tv_sec * 1000 + t.tv_nsec / 1000000;
}

/* Collect the answer until `end`, "OK" or "ERROR". */
static int wait_reply(const char *end, int ms)
{
	size_t n = 0;
	long stop = now_ms() + ms, left;

	reply[0] = 0;
	while ((left = stop - now_ms()) > 0) {
		struct pollfd p = { fd, POLLIN, 0 };
		if (poll(&p, 1, left) <= 0)
			break;
		ssize_t r = read(fd, reply + n, sizeof(reply) - 1 - n);
		if (r <= 0)
			break;
		n += r;
		reply[n] = 0;
		if (end && strstr(reply, end)) return 0;
		if (strstr(reply, "\r\nOK\r\n")) return 0;
		if (strstr(reply, "ERROR")) return -EIO;
		if (n == sizeof(reply) - 1) return -EOVERFLOW;
	}
	return -ETIMEDOUT;
}

static int at(const char *cmd, int ms)
{
	char line[80];
	int n = snprintf(line, sizeof line, "%s\r", cmd);

	if (n >= (int)sizeof line)
		return -EINVAL;
	tcflush(fd, TCIFLUSH);
	if (write(fd, line, n) != n)
		return -EIO;
	return wait_reply(NULL, ms);
}

int modem_open(void)
{
	struct termios t;

	if (fd >= 0)
		return 0;
	fd = open(MODEM, O_RDWR | O_NOCTTY);
	if (fd < 0)
		return -errno;
	tcgetattr(fd, &t);
	cfmakeraw(&t);
	cfsetspeed(&t, B115200);
	t.c_cflag |= CLOCAL | CREAD;
#ifndef AURORA_EMULATOR
	t.c_cflag |= CRTSCTS;					/* RTS and CTS, done by the UART itself */
#endif
	t.c_cc[VMIN] = 1; t.c_cc[VTIME] = 0;
	tcsetattr(fd, TCSANOW, &t);
	int e = at("ATE0", 500);
	if (!e) at("AT+IFC=2,2", 500);				/* the same at the modem's end; not every modem has it */
	if (!e) e = at("AT+CPIN?", 500);
	if (!e && !strstr(reply, "READY")) e = -EACCES;		/* SIM locked or missing */
	if (!e) e = at("AT+CMGF=1", 500);			/* SMS in text mode */
	if (!e) e = at("AT+CFUN=1", 2000);			/* radio on */
	if (e) { close(fd); fd = -1; }
	return e;
}

int modem_info(struct modem_info *m)
{
	int e, st = 0, q = 99;
	char *p;

	memset(m, 0, sizeof *m);
	if ((e = modem_open()) || (e = at("AT+C5GREG?", 500)))
		return e;
	if ((p = strstr(reply, "+C5GREG:"))) sscanf(p, "+C5GREG: %*d,%d", &st);
	m->registered = st == 1 || st == 5;			/* home or roaming */
	if ((e = at("AT+CSQ", 500)))
		return e;
	if ((p = strstr(reply, "+CSQ:"))) sscanf(p, "+CSQ: %d", &q);
	m->bars = q > 31 ? 0 : q >= 20 ? 4 : q >= 15 ? 3 : q >= 10 ? 2 : 1;
	if ((e = at("AT+COPS?", 500)))
		return e;
	if ((p = strchr(reply, '"'))) sscanf(p, "\"%31[^\"]", m->oper);
	return 0;
}

int modem_time(char *out, size_t n)
{
	int yy, mo, d, h, mi, e;
	char *p;

	if ((e = modem_open()) || (e = at("AT+CCLK?", 500)))
		return e;
	p = strstr(reply, "+CCLK:");
	if (!p || sscanf(p, "+CCLK: \"%d/%d/%d,%d:%d", &yy, &mo, &d, &h, &mi) != 5 || yy < 24 || yy > 69)
		return -EAGAIN;					/* the network has not told us yet */
	snprintf(out, n, "20%02d-%02d-%02d %02d:%02d", yy, mo, d, h, mi);
	return 0;
}

int modem_sms(const char *number, const char *text)
{
	char cmd[48];
	int e;

	if ((e = modem_open()))
		return e;
	if (strspn(number, "+0123456789") != strlen(number) || strlen(number) > 20 || strlen(text) > 160 ||
	    strpbrk(text, "\x1a\x1b\r\n"))
		return -EINVAL;
	snprintf(cmd, sizeof cmd, "AT+CMGS=\"%s\"\r", number);
	tcflush(fd, TCIFLUSH);
	if (write(fd, cmd, strlen(cmd)) < 0 || (e = wait_reply("> ", 5000)))
		return e ? e : -EIO;
	if (write(fd, text, strlen(text)) < 0 || write(fd, "\x1a", 1) != 1)
		return -EIO;
	e = wait_reply(NULL, 30000);
	return e ? e : strstr(reply, "+CMGS:") ? 0 : -EIO;
}

int modem_data(const char *apn)
{
	char cmd[80];
	int e;

	if ((e = modem_open()))
		return e;
	if (strlen(apn) > 40 || strpbrk(apn, "\"\r\n"))
		return -EINVAL;
	snprintf(cmd, sizeof cmd, "AT+CGDCONT=1,\"IP\",\"%s\"", apn);
	return (e = at(cmd, 500)) ? e : at("AT+CGACT=1,1", 10000);
}
