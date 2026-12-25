// Model of the micro-LED projector (JBD 0.13", 640 x 480, 4 bits, green) on
// SPI/QSPI, mode 3. What it does comes from public descriptions of the JBD4010
// panel in existing glasses; the maker's data sheet is not public. The layout of
// the four-line transfer (0x62) is our assumption.
#pragma once
#include <cstdint>
#include <cstdio>
#include <string>
#include <vector>

struct Panel {
    static const int W = 640, H = 480;
    std::vector<uint8_t> cur = std::vector<uint8_t>(W * H / 2, 0x55), shown = std::vector<uint8_t>(W * H / 2, 0);
    bool sck_d = true, cs_d = true, enabled = false, unlocked = false; int bits = 0, n = 0; uint8_t in = 0, op = 0;
    uint32_t pos = 0; int held = -1; uint64_t frames = 0, errors = 0, pixels = 0; uint8_t bright = 0; uint8_t out = 0; bool changed = false;
    uint8_t d_i = 0;
    void bad(const char *s) { if (errors++ < 10) fprintf(stderr, "\ng1r1sim: projector: %s\n", s); }
    bool quad() const { return op == 0x62 && n >= 5; }
    void put(uint8_t b) { uint32_t a = ((pos >> 10) * W + (pos & 1023)) / 2; if (a < cur.size()) cur[a] = b; else bad("pixels outside the picture"); pos += 2; if ((pos & 1023) == W) pos += 1024 - W; pixels += 2; }
    void byte(uint8_t b) {
        if (n == 0) { op = b; pos = 0; held = -1; }
        else if (op == 0x02 || op == 0x62) {
            if (n <= 3) pos = pos << 8 | b;
            else if (n == 4) { if (b != 0xFF) bad("no 0xFF before the pixels"); }
            else { if (held >= 0) put((uint8_t)held); held = b; }          // the last byte of a transfer is not a pixel
        } else if (op == 0x46 && n == 1) bright = b;
        n++;
        out = op == 0x9F ? (n == 2 ? 0x40 : n == 3 ? 0x10 : 0) : 0;         // one empty byte, then the identity
    }
    void end() {
        if (bits) bad("transfer ends inside a byte");
        if (op == 0x66) unlocked = true;
        if (op == 0x99) { if (!unlocked) bad("reset without unlock"); enabled = false; unlocked = false; }
        if (op == 0xA3) enabled = true;
        if (op == 0x97) { shown = cur; if (enabled) { frames++; changed = true; } }
    }
    void step(bool cs_n, bool sck, uint8_t d, uint8_t oe) {
        if (cs_n != cs_d) {
            if (!sck || !sck_d) bad("SCK low at select");
            if (cs_n) { if (n) end(); } else { n = 0; bits = 0; op = 0; out = 0; }
        } else if (!cs_n && sck && !sck_d) {               // rising: sample
            bool q = quad();
            if (q ? oe != 15 : (oe & 3) != 1) bad("wrong lines driven");
            if (q) { in = in << 4 | (d & 15); bits += 4; } else { in = in << 1 | (d & 1); bits++; }
            if (bits == 8) { bits = 0; byte(in); }
        } else if (!cs_n && !sck && sck_d) {               // falling: next answer bit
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
