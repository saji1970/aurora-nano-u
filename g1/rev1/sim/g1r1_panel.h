// Model of the micro-LED projector (JBD 0.13", 640 x 480, 4 bits, green) on
// SPI/QSPI, mode 3. It follows the data sheet JBD013VGA, version 2.0: line n carries
// bit n of a pixel, 4 clocks after the last pixel, 1 us of rest (data line still)
// after a command, 1 ms after "show", and black at four positions before it is
// switched on. One call of step() is one clock of 48 MHz.
#pragma once
#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

struct Panel {
    static const int W = 640, H = 480;
    std::vector<uint8_t> cur = std::vector<uint8_t>(W * H / 2, 0x55), shown = std::vector<uint8_t>(W * H / 2, 0);
    bool sck_d = true, cs_d = true, enabled = false, unlocked = false; int bits = 0, n = 0; uint8_t in = 0, op = 0;
    uint32_t pos = 0; std::vector<uint8_t> held; uint64_t t = 0, cs_up = 0, cs_low = 0, synced = 0; uint8_t d0_d = 0, corner[2] = {}, corners = 0; bool one = false, dir_d = false, dir_used = false; uint64_t frames = 0, errors = 0, pixels = 0; uint8_t bright = 0; uint8_t out = 0; bool changed = false;
    uint8_t d_i = 0;
    void bad(const char *s) { if (errors++ < 10) fprintf(stderr, "\ng1r1sim: projector: %s\n", s); }
    bool quad() const { return op == 0x62 && n >= 5; }
    void put(uint8_t b) { uint32_t a = ((pos >> 10) * W + (pos & 1023)) / 2; if (a < cur.size()) cur[a] = b; else bad("pixels outside the picture"); pos += 2; if ((pos & 1023) == W) pos += 1024 - W; pixels += 2; }
    void byte(uint8_t b) {
        if (n == 0) { op = b; pos = 0; held.clear(); }
        else if (op == 0x02 || op == 0x62) {
            if (n <= 3) pos = pos << 8 | b;
            else if (n == 4) { if (b != 0xFF) bad("no 0xFF before the pixels"); }
            else { held.push_back(b); if (held.size() > (op == 0x62 ? 2 : 1)) { put(held[0]); held.erase(held.begin()); } }   // the last 4 clocks carry no pixel
        } else if (op == 0x46 && n == 1) bright = b;
        else if (op == 0xC0 && n <= 2) corner[n - 1] = b;
        n++;
        out = op == 0x9F ? (n == 2 ? 0x40 : n == 3 ? 0x10 : 0) : 0;         // one empty byte, then the identity
    }
    void end() {
        if (bits) bad("transfer ends inside a byte");
        if (synced && t - synced < 48000 && op != 0x9F) bad("no 1 ms of rest after show");
        if ((op == 0x02 || op == 0x62) && held.size() != (op == 0x62 ? 2 : 1)) bad("too few closing clocks");
        one = n == 1;
        if (op == 0x66) unlocked = true;
        if (op == 0x99) { if (!unlocked) bad("reset without unlock"); enabled = false; unlocked = false; corners = 0; }
        if (op == 0xA3) { enabled = true; if (corners != 15) bad("switched on before black at the four positions"); }
        if (op == 0x97) { shown = cur; synced = t;
            bool black = true; for (uint8_t b : cur) black &= !b;
            if (black && (corner[0] % 24 == 0) && (corner[1] % 20 == 0)) corners |= 1 << (corner[0] / 24 * 2 + corner[1] / 20);
            if (enabled) { frames++; changed = true; } }
    }
    // A level shifter for D1 follows D4 (pulled down when the chip leaves it alone): high = towards the display
    void step(bool cs_n, bool sck, uint8_t d, uint8_t oe) {
        t++;
        const bool dir = oe & d & 16; dir_used |= dir;
        if ((oe & 2) && !dir) bad("chip and level shifter both drive D1");
        if (dir && !dir_d && (oe & 2)) bad("level shifter turns too late");
        if (dir && !cs_n && op == 0x9F) bad("level shifter turned away while the display answers");
        dir_d = dir; oe &= 15; d &= 15;
        if (one && t - cs_up < 48 && ((d & 1) != d0_d || !(oe & 1))) { bad("data line moved within 1 us of a command"); one = false; }
        d0_d = d & 1;
        if (cs_n != cs_d) {
            if (!sck || !sck_d) bad("SCK low at select");
            if (cs_n) { cs_up = t; one = false; if (n) end(); } else { if (t - cs_up < 48) bad("no 1 us between two commands"); cs_low = t; n = 0; bits = 0; op = 0; out = 0; }
        } else if (!cs_n && sck && !sck_d) {               // rising: sample
            bool q = quad();
            if (q ? oe != 15 : (oe & 3) != 1) bad("wrong lines driven");
            if (q) { in = in << 4 | (d & 15); bits += 4; } else { in = in << 1 | (d & 1); bits++; }
            if (bits == 8) { bits = 0; byte(in); }
        } else if (!cs_n && !sck && sck_d) {
            if (t - cs_low < 2) bad("SCK too soon after select");               // falling: next answer bit
            d_i = (out >> 7 & 1) << 1; out <<= 1;
        }
        cs_d = cs_n; sck_d = sck;
    }
    void save(const std::string &p) {
        FILE *f = fopen(p.c_str(), "wb"); if (!f) return;
        fprintf(f, "P6\n%d %d\n255\n", W, H);
        for (int i = 0; i < W * H; i++) { int v = (i & 1 ? shown[i / 2] & 15 : shown[i / 2] >> 4) * 17; uint8_t c[3] = {(uint8_t)(v / 4), (uint8_t)v, (uint8_t)(v / 3)}; fwrite(c, 1, 3, f); }
        fclose(f); fprintf(stderr, "\ng1r1sim: projector -> %s\n", p.c_str());
    }
};
