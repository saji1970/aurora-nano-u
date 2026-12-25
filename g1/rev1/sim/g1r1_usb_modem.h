// The 5G modem's USB side, for the simulation: a full-speed USB device that
// works on the D+/D- wires (NRZI, bit stuffing, CRC, handshakes) and shows up
// as a CDC-ECM network adapter, the standard class many 5G modules offer.
//
// Behind it, libslirp plays the mobile network: DHCP, and TCP/UDP to the
// computer that runs the simulation, which the chip sees as 10.0.2.2. So a
// program on this computer can be the command centre. There is no radio.
#pragma once
#include <arpa/inet.h>
#include <poll.h>
#include <slirp/libslirp.h>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <deque>
#include <vector>

struct UsbModem {
    typedef std::vector<uint8_t> Bytes;
    enum { SE0 = 0, K = 1, J = 2 };                       // {dp, dm}
    enum { OUT = 0xE1, IN = 0x69, SOF = 0xA5, SETUP = 0x2D, DATA0 = 0xC3, DATA1 = 0x4B, ACK = 0xD2, NAK = 0x5A, STALL = 0x1E };
    bool on = true, trace = false;
    uint64_t rx_frames = 0, tx_frames = 0, resets = 0, crc_errors = 0, rx_bytes = 0, repeats = 0;

    // ---- what the rest of the test bench calls
    int  dp() const { return on ? line >> 1 : 0; }
    int  dm() const { return on ? line & 1 : 0; }
    void step(bool host_oe, bool host_dp, bool host_dm) {  // once per 48 MHz clock, 4 per bit
        if (!on) return;
        if (tx_wait && --tx_wait == 0) { tx_on = true; tx_pos = 0; }
        int l = host_oe ? (host_dp << 1 | host_dm) : J;
        if (tx_on) {
            l = tx[tx_pos >> 2];
            if (++tx_pos >> 2 == tx.size()) { tx_on = false; tx.clear(); }
        } else receive(l);
        line = l;
    }
    void link(bool up) { if (up != linked) { linked = up; notify(); } }
    void network(uint64_t ns) {                            // every now and then, with the simulated time
        now_ns = ns;
        if (!slirp) start_network();
        for (size_t i = 0; i < timers.size(); i++)
            if (timers[i]->at >= 0 && (int64_t)(now_ns / 1000000) >= timers[i]->at) { timers[i]->at = -1; timers[i]->cb(timers[i]->arg); }
        fds.clear();
        uint32_t t = 0;
        slirp_pollfds_fill(slirp, &t, [](int fd, int ev, void *o) {
            short e = 0;
            if (ev & SLIRP_POLL_IN) e |= POLLIN;
            if (ev & SLIRP_POLL_OUT) e |= POLLOUT;
            if (ev & SLIRP_POLL_PRI) e |= POLLPRI;
            auto *u = (UsbModem *)o; u->fds.push_back({fd, e, 0}); return (int)u->fds.size() - 1; }, this);
        int r = poll(fds.data(), fds.size(), 0);
        slirp_pollfds_poll(slirp, r < 0, [](int i, void *o) {
            short e = ((UsbModem *)o)->fds[i].revents; int v = 0;
            if (e & POLLIN) v |= SLIRP_POLL_IN;
            if (e & POLLOUT) v |= SLIRP_POLL_OUT;
            if (e & POLLPRI) v |= SLIRP_POLL_PRI;
            if (e & POLLERR) v |= SLIRP_POLL_ERR;
            if (e & POLLHUP) v |= SLIRP_POLL_HUP;
            return v; }, this);
    }

private:
    // ---------------------------------------------------------------- wires to packets
    int line = J, last = J, phase = 0, prev = J, ones = 0, nbit = 0, se0 = 0; uint8_t sh = 0xFF;
    bool synced = false, drop = false; Bytes pkt;
    std::vector<uint8_t> tx; size_t tx_pos = 0; int tx_wait = 0; bool tx_on = false;

    void receive(int l) {
        if (l == SE0) { if (++se0 == 480) bus_reset(); } else se0 = 0;      // SE0 for 10 us
        if (l != last) { last = l; phase = 0; }
        if (phase++ % 4 != 1) return;
        if (l == SE0) { if (synced) { synced = false; if (nbit == 0) packet(); } sh = 0xFF; prev = J; return; }
        bool b = l == prev; prev = l;
        if (!synced) { sh = sh >> 1 | b << 7; if (sh == 0x80) { synced = true; ones = 1; nbit = 0; pkt.clear(); sh = 0; } return; }
        if (ones == 6) { ones = 0; return; }                                 // stuffed bit
        ones = b ? ones + 1 : 0;
        sh = sh >> 1 | b << 7;
        if (++nbit == 8) { nbit = 0; pkt.push_back(sh); }
    }
    void send(const Bytes &p) {
        tx.clear(); int s = J, n = 0;
        auto bit = [&](bool b) {
            if (!b) s = s == J ? K : J;
            tx.push_back(s); n = b ? n + 1 : 0;
            if (n == 6) { s = s == J ? K : J; tx.push_back(s); n = 0; }
        };
        for (int i = 0; i < 8; i++) bit(i == 7);
        for (uint8_t c : p) for (int i = 0; i < 8; i++) bit(c >> i & 1);
        tx.push_back(SE0); tx.push_back(SE0); tx.push_back(J);
        tx_wait = 24;                                                        // 6 bit times: end of packet, then the gap
    }
    static uint16_t crc16(const uint8_t *p, size_t n) {
        uint16_t c = 0xFFFF;
        for (size_t i = 0; i < n; i++) { c ^= p[i]; for (int b = 0; b < 8; b++) c = c & 1 ? c >> 1 ^ 0xA001 : c >> 1; }
        return ~c;
    }
    void handshake(uint8_t pid) { send({pid}); }
    void send_data(bool tog, const Bytes &d) {
        Bytes p{(uint8_t)(tog ? DATA1 : DATA0)}; p.insert(p.end(), d.begin(), d.end());
        uint16_t c = crc16(d.data(), d.size()); p.push_back(c & 0xFF); p.push_back(c >> 8);
        send(p);
    }

    // ---------------------------------------------------------------- packets to endpoints
    struct InEp { std::deque<Bytes> q; bool tog = false; } in[3];            // 0 control, 1 notifications, 2 network
    bool out_tog = false; Bytes frame;
    int addr = 0, new_addr = -1, token = 0, tok_ep = 0, in_wait = -1;
    bool stall0 = false, configured = false, data_alt = false, linked = false;
    Bytes ctl_req;

    void bus_reset() { resets++; addr = 0; new_addr = -1; token = 0; in_wait = -1; configured = data_alt = stall0 = false; reset_eps(); in[0].q.clear(); }
    void reset_eps() { for (int i = 1; i < 3; i++) { in[i].q.clear(); in[i].tog = false; } out_tog = false; frame.clear(); }

    void packet() {
        if (pkt.empty()) return;
        uint8_t pid = pkt[0];
        if ((pid & 15) != (~pid >> 4 & 15)) return;
        if (pid == SOF) return;
        if (pid == SETUP || pid == OUT || pid == IN) {
            token = 0; in_wait = -1;
            if (pkt.size() != 3 || (pkt[1] & 0x7F) != addr) return;
            token = pid; tok_ep = pkt[1] >> 7 | (pkt[2] & 7) << 1;
            if (pid == IN) do_in();
            return;
        }
        if (pid == ACK) {
            if (in_wait >= 0) {
                InEp &e = in[in_wait]; e.q.pop_front(); e.tog = !e.tog;
                if (in_wait == 0 && new_addr >= 0) { addr = new_addr; new_addr = -1; }
            }
            in_wait = -1; return;
        }
        if (pid != DATA0 && pid != DATA1) return;
        int t = token; token = 0;
        if ((t != SETUP && t != OUT) || pkt.size() < 3) return;
        size_t n = pkt.size() - 3;
        if (crc16(&pkt[1], n) != (pkt[n + 1] | pkt[n + 2] << 8)) { crc_errors++; return; }
        if (t == SETUP) { if (tok_ep == 0 && n == 8) { handshake(ACK); setup(&pkt[1]); } return; }
        if (tok_ep == 0) { handshake(stall0 ? STALL : ACK); return; }        // status stage, or data we do not need
        if (tok_ep != 2) { handshake(STALL); return; }
        handshake(ACK);
        if ((pid == DATA1) != out_tog) { repeats++; return; }
        rx_bytes += n;                               // a repeat: our ACK was lost
        out_tog = !out_tog;
        frame.insert(frame.end(), pkt.begin() + 1, pkt.begin() + 1 + n);
        if (n < 64) { if (linked && slirp && !frame.empty()) { rx_frames++; slirp_input(slirp, frame.data(), (int)frame.size()); } frame.clear(); }
    }
    void do_in() {
        token = 0;
        if (tok_ep > 2 || (tok_ep == 0 && stall0)) { handshake(STALL); return; }
        InEp &e = in[tok_ep];
        if (e.q.empty()) { handshake(NAK); return; }
        send_data(e.tog, e.q.front()); in_wait = tok_ep;
    }

    // ---------------------------------------------------------------- control requests
    void answer(const Bytes &d, unsigned want) {
        size_t n = d.size() < want ? d.size() : want;
        for (size_t i = 0; i < n; i += 64) in[0].q.push_back(Bytes(d.begin() + i, d.begin() + (n - i < 64 ? n : i + 64)));
        if (n == 0 || (n < want && n % 64 == 0)) in[0].q.push_back({});
    }
    static Bytes str(const char *s) { Bytes b{(uint8_t)(2 + 2 * strlen(s)), 3}; for (; *s; s++) { b.push_back(*s); b.push_back(0); } return b; }
    void setup(const uint8_t *r) {
        unsigned type = r[0], req = r[1], val = r[2] | r[3] << 8, idx = r[4] | r[5] << 8, len = r[6] | r[7] << 8;
        if (trace) fprintf(stderr, "[usb setup %02x %02x %04x %04x %u]\n", type, req, val, idx, len);
        in[0].q.clear(); in[0].tog = true; stall0 = false;
        // 0x1209:0x0001 is the pid.codes test ID
        static const Bytes dev{18, 1, 0x10, 0x01, 2, 0, 0, 64, 0x09, 0x12, 0x01, 0x00, 0x00, 0x01, 1, 2, 0, 1};
        static const Bytes cfg{
            9, 2, 80, 0, 2, 1, 0, 0x80, 250,
            9, 4, 0, 0, 1, 2, 6, 0, 0,                      // communications interface, ECM
            5, 0x24, 0x00, 0x10, 0x01,                      // CDC header
            5, 0x24, 0x06, 0, 1,                            // union: 0 controls 1
            13, 0x24, 0x0F, 3, 0, 0, 0, 0, 0xEA, 0x05, 0, 0, 0,   // Ethernet: MAC in string 3, 1514-byte frames
            7, 5, 0x81, 3, 16, 0, 10,                       // notifications every 10 ms
            9, 4, 1, 0, 0, 10, 0, 0, 0,                     // data interface, off
            9, 4, 1, 1, 2, 10, 0, 0, 0,                     // data interface, on
            7, 5, 0x82, 2, 64, 0, 0,
            7, 5, 0x02, 2, 64, 0, 0};
        if (type == 0x80 && req == 6) {
            switch (val >> 8) {
            case 1: answer(dev, len); return;
            case 2: { static_assert(9 + 9 + 5 + 5 + 13 + 7 + 9 + 9 + 7 + 7 == 80, "wTotalLength"); answer(cfg, len); return; }
            case 3: switch (val & 0xFF) {
                case 0: answer({4, 3, 0x09, 0x04}, len); return;
                case 1: answer(str("Aurora"), len); return;
                case 2: answer(str("5G modem model"), len); return;
                case 3: answer(str("02005E105A01"), len); return; }
            }
        }
        else if (type == 0x00 && req == 5) { new_addr = val; answer({}, 0); return; }
        else if (type == 0x00 && req == 9) { configured = val == 1; data_alt = false; reset_eps(); answer({}, 0); return; }
        else if (type == 0x01 && req == 11) { if (idx == 1) { data_alt = val == 1; reset_eps(); if (data_alt) notify(); } answer({}, 0); return; }
        else if ((type & 0x9F) == 0x80 && req == 0) { answer({0, 0}, len); return; }
        else if (type == 0x80 && req == 8) { answer({(uint8_t)configured}, len); return; }
        else if (type == 0x81 && req == 10) { answer({(uint8_t)(idx == 1 && data_alt)}, len); return; }
        else if (type == 0x02 && (req == 1 || req == 3)) { if (idx == 2) out_tog = false; else if (idx > 0x80 && idx < 0x83) in[idx & 3].tog = false; answer({}, 0); return; }
        else if (type == 0x21 && req == 0x43) { answer({}, 0); return; }                 // packet filter: we pass everything
        stall0 = true;
    }
    void notify() {
        if (!configured || !data_alt) return;
        in[1].q.push_back({0xA1, 0x00, (uint8_t)linked, 0, 0, 0, 0, 0});
    }

    // ---------------------------------------------------------------- the network behind the modem
    struct Timer { SlirpTimerCb cb; void *arg; int64_t at; };
    Slirp *slirp = nullptr; std::vector<Timer *> timers; std::vector<pollfd> fds; uint64_t now_ns = 0;

    void to_chip(const uint8_t *p, size_t n) {
        if (!linked || !data_alt || in[2].q.size() > 2000) return;           // like a radio, drop when the queue is full
        tx_frames++;
        for (size_t i = 0; i <= n; i += 64) in[2].q.push_back(Bytes(p + i, p + (n - i < 64 ? n : i + 64)));
    }
    void start_network() {
        static SlirpCb cb;
        memset(&cb, 0, sizeof cb);
        cb.send_packet = [](const void *b, size_t n, void *o) -> ssize_t { ((UsbModem *)o)->to_chip((const uint8_t *)b, n); return n; };
        cb.guest_error = [](const char *m, void *) { fprintf(stderr, "[network model: %s]\n", m); };
        cb.clock_get_ns = [](void *o) -> int64_t { return ((UsbModem *)o)->now_ns; };
        cb.timer_new = [](SlirpTimerCb c, void *a, void *o) -> void * { auto *t = new Timer{c, a, -1}; ((UsbModem *)o)->timers.push_back(t); return t; };
        cb.timer_free = [](void *t, void *o) { auto &v = ((UsbModem *)o)->timers; for (size_t i = 0; i < v.size(); i++) if (v[i] == t) { v.erase(v.begin() + i); break; } delete (Timer *)t; };
        cb.timer_mod = [](void *t, int64_t ms, void *) { ((Timer *)t)->at = ms; };
        cb.register_poll_fd = [](int, void *) {};
        cb.unregister_poll_fd = [](int, void *) {};
        cb.notify = [](void *) {};
        SlirpConfig c;
        memset(&c, 0, sizeof c);
        c.version = 1; c.in_enabled = true;
        inet_pton(AF_INET, "10.0.2.0", &c.vnetwork); inet_pton(AF_INET, "255.255.255.0", &c.vnetmask);
        inet_pton(AF_INET, "10.0.2.2", &c.vhost); inet_pton(AF_INET, "10.0.2.15", &c.vdhcp_start); inet_pton(AF_INET, "10.0.2.3", &c.vnameserver);
        slirp = slirp_new(&c, &cb, this);
        if (!slirp) { fprintf(stderr, "g1r1sim: libslirp does not start\n"); exit(2); }
    }
};
