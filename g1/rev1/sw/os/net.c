/* Mobile data. The modem's data link is a USB network adapter; the
 * netd script brings it up and gets an address. Messages for the command
 * centre are plain HTTP POSTs. NOT ENCRYPTED: this proves the link; TLS and a
 * device identity must come before any real use. */
#include <arpa/inet.h>
#include <errno.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <stdio.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>
#include "aurora.h"

int net_address(char *out, size_t n)
{
	struct ifaddrs *all, *i;
	int e = -ENETDOWN;

	if (getifaddrs(&all))
		return -errno;
	for (i = all; i && e; i = i->ifa_next)
		if (i->ifa_addr && i->ifa_addr->sa_family == AF_INET && !(i->ifa_flags & IFF_LOOPBACK)) {
			inet_ntop(AF_INET, &((struct sockaddr_in *)i->ifa_addr)->sin_addr, out, n);
			e = 0;
		}
	freeifaddrs(all);
	return e;
}

static int send_all(int s, const void *p, size_t n)
{
	for (const char *c = p; n; ) {
		ssize_t r = send(s, c, n, MSG_NOSIGNAL);
		if (r <= 0) return r ? -errno : -EIO;
		c += r; n -= r;
	}
	return 0;
}

/* The address of the command centre is one line, "a.b.c.d port", in this file. */
#define CENTRE "/data/command-centre.txt"

int centre_post(const char *path, const char *type, const void *body, size_t len, char *reply, size_t rn)
{
	char ip[16], buf[1024];
	unsigned port;
	size_t n = 0;
	struct sockaddr_in a = { .sin_family = AF_INET };
	struct timeval t = { .tv_sec = 10 };
	FILE *f = fopen(CENTRE, "r");
	int ok = f && fscanf(f, "%15s %u", ip, &port) == 2 && port < 65536 && inet_pton(AF_INET, ip, &a.sin_addr) == 1;

	if (f) fclose(f);
	if (!ok)
		return -EDESTADDRREQ;
	a.sin_port = htons(port);
	int s = socket(AF_INET, SOCK_STREAM, 0), e;
	if (s < 0)
		return -errno;
	setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &t, sizeof t);
	setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof t);
	int h = snprintf(buf, sizeof buf, "POST %s HTTP/1.0\r\nHost: %s\r\nContent-Type: %s\r\nContent-Length: %zu\r\n\r\n", path, ip, type, len);
	e = connect(s, (struct sockaddr *)&a, sizeof a) ? -errno : 0;
	if (!e) e = send_all(s, buf, h);
	if (!e) e = send_all(s, body, len);
	while (!e && n < sizeof buf - 1) {
		ssize_t r = recv(s, buf + n, sizeof buf - 1 - n, 0);
		if (r < 0) e = -errno;
		if (r <= 0) break;
		n += r;
	}
	close(s);
	if (e)
		return e;
	buf[n] = 0;
	char *b = strstr(buf, "\r\n\r\n");
	int code = 0;
	if (!b || sscanf(buf, "HTTP/%*s %d", &code) != 1 || code != 200)
		return -EPROTO;
	snprintf(reply, rn, "%s", b + 4);
	for (char *c = reply; *c; c++) if ((unsigned char)*c < 32 || (unsigned char)*c > 126) *c = ' ';
	return 0;
}
