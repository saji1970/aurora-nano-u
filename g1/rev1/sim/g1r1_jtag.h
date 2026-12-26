// JTAG pins driven over a socket with OpenOCD's "remote_bitbang" protocol.
// g1r1sim --jtag PORT listens on 127.0.0.1:PORT; the chip runs on meanwhile.
#pragma once
#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/tcp.h>
#include <sys/socket.h>
#include <unistd.h>
#include <cstdint>
#include <cstdio>

struct Jtag {
    int srv = -1, con = -1; bool tck = false, tms = true, tdi = true, trst_n = false; bool quit = false; int wait = 0;
    char in[4096]; ssize_t n = 0, at = 0;
    void listen_on(int port) {
        srv = socket(AF_INET, SOCK_STREAM, 0); int one = 1; setsockopt(srv, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
        sockaddr_in a{}; a.sin_family = AF_INET; a.sin_port = htons(port); a.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        if (bind(srv, (sockaddr *)&a, sizeof a) || listen(srv, 1)) { perror("g1r1sim: jtag"); exit(2); }
        fcntl(srv, F_SETFL, O_NONBLOCK); trst_n = true;
    }
    // Once per chip clock: at most one pin change every 6 clocks, so TCK stays below clk / 12.
    void step(bool tdo) {
        if (srv < 0 || wait-- > 0) return;
        if (con < 0) {
            wait = 1000; con = accept(srv, nullptr, nullptr); if (con < 0) return;
            fcntl(con, F_SETFL, O_NONBLOCK); int one = 1; setsockopt(con, IPPROTO_TCP, TCP_NODELAY, &one, sizeof one);
        }
        if (at == n) {
            at = 0; n = read(con, in, sizeof in);
            if (n == 0) { close(con); con = -1; n = 0; return; }
            if (n < 0) { n = 0; wait = 50; return; }
        }
        char c = in[at++]; wait = 5;
        if (c >= '0' && c <= '7') { int v = c - '0'; tck = v & 4; tms = v & 2; tdi = v & 1; }
        else if (c == 'R') { char r = tdo ? '1' : '0'; if (write(con, &r, 1) != 1) quit = true; }
        else if (c >= 'r' && c <= 'u') trst_n = !((c - 'r') & 2);
        else if (c == 'Q') { close(con); con = -1; n = at = 0; }
    }
};
