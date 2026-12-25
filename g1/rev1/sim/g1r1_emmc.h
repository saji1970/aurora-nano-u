// The built-in storage chip, for the simulation: an eMMC of the 5.1 command
// set on its real pins (command line and 1 or 8 data lines, with CRCs), backed
// by a file. Writes go back to the file at the end.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <string>
#include <vector>

struct Emmc {
    std::vector<uint8_t> img; std::string path; bool dirty = false, trace = false;
    uint64_t reads = 0, writes = 0, crc_errors = 0;
    uint8_t cmd_i = 1, dat_i = 0xFF;                       // what the chip puts on the wires

    void open(const char *p) {
        path = p; FILE *f = fopen(p, "rb");
        if (!f) { fprintf(stderr, "g1r1sim: cannot open %s\n", p); exit(2); }
        fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
        img.assign(((size_t)n + 511) / 512 * 512, 0); if (fread(img.data(), 1, n, f) != (size_t)n) exit(2); fclose(f);
        ready();
        fprintf(stderr, "g1r1sim: eMMC %s, %zu KB\n", p, img.size() >> 10);
    }
    void blank(size_t kb) { img.assign(kb << 10, 0); ready(); }     // factory-new, nothing is kept
    void ready() {
        memset(ext, 0, sizeof ext);
        uint32_t s = (uint32_t)(img.size() / 512);
        ext[192] = 8; ext[194] = 2; ext[196] = 1;          // revision 5.1, 26 MHz
        for (int i = 0; i < 4; i++) ext[212 + i] = s >> (8 * i);
        ext[248] = 10; ext[504] = 1;
    }
    void save() { if (dirty && !path.empty()) { FILE *f = fopen(path.c_str(), "wb"); if (f) { fwrite(img.data(), 1, img.size(), f); fclose(f); } } }

    // called after every clock of the chip; outputs change on the falling edge
    void step(bool clk, bool rst_n, bool cmd_oe, bool cmd, bool dat_oe, uint8_t dat) {
        if (img.empty()) return;
        if (!rst_n) { reset(); ck = clk; return; }
        if (clk && !ck) rise(cmd_oe ? cmd : 1, dat_oe ? dat : 0xFF);
        if (!clk && ck) fall();
        ck = clk;
    }

private:
    uint8_t ext[512]; bool ck = false;
    std::deque<uint8_t> cq, dq;                            // bits for the command line, values for the data lines
    uint64_t csh = 0; int cn = 0;
    enum { IDLE = 0, READY, IDENT, STBY, TRAN } st = IDLE;
    int polls = 0; uint32_t rca = 0, lba = 0, count = 0; bool counted = false;
    enum { NONE, READ, WRITE } xfer = NONE; bool multi = false;
    bool wide() const { return ext[183] == 2; }
    std::vector<uint8_t> wr; int wn = -1; uint16_t wcrc[8], rcrc[8]; uint8_t bits = 0;

    void reset() { cq.clear(); dq.clear(); cn = 0; st = IDLE; polls = 0; xfer = NONE; counted = false; wn = -1; ext[183] = 0; cmd_i = 1; dat_i = 0xFF; }
    static uint8_t crc7(const uint8_t *p, int n) {
        uint8_t c = 0;
        for (int i = 0; i < n; i++) for (int b = 7; b >= 0; b--) c = (uint8_t)((c << 1 & 0x7F) ^ (((c >> 6) ^ (p[i] >> b)) & 1 ? 9 : 0));
        return c;
    }
    static uint16_t crc16(uint16_t c, int b) { return (uint16_t)(c << 1) ^ (((c >> 15) ^ b) & 1 ? 0x1021 : 0); }
    void put(const uint8_t *p, int n) { for (int i = 0; i < 4; i++) cq.push_back(1); for (int i = 0; i < n; i++) for (int b = 7; b >= 0; b--) cq.push_back(p[i] >> b & 1); }
    void r1(int c) {
        uint32_t s = (uint32_t)(xfer == READ ? 5 : xfer == WRITE ? 6 : st) << 9 | 1 << 8;
        uint8_t r[6] = {(uint8_t)c, (uint8_t)(s >> 24), (uint8_t)(s >> 16), (uint8_t)(s >> 8), (uint8_t)s, 0};
        r[5] = crc7(r, 5) << 1 | 1; put(r, 6);
    }
    void r2(const uint8_t *v) { uint8_t r[17] = {0x3F}; memcpy(r + 1, v, 15); r[16] = crc7(v, 15) << 1 | 1; put(r, 17); }
    void busy(int clocks) { for (int i = 0; i < clocks; i++) dq.push_back(0xFE); }
    void block(const uint8_t *p, int wait) {
        uint16_t c[8] = {0};
        for (int i = 0; i < wait; i++) dq.push_back(0xFF);
        dq.push_back(wide() ? 0x00 : 0xFE);
        auto out = [&](uint8_t v) { dq.push_back(v); for (int l = 0; l < 8; l++) c[l] = crc16(c[l], v >> l & 1); };
        for (int i = 0; i < 512; i++)
            if (wide()) out(p[i]); else for (int b = 7; b >= 0; b--) out(0xFE | (p[i] >> b & 1));
        for (int b = 15; b >= 0; b--) { uint8_t v = 0; for (int l = 0; l < 8; l++) v |= (c[l] >> b & 1) << l; dq.push_back(wide() ? v : v | 0xFE); }
        dq.push_back(0xFF);
    }
    void next_read(int wait) {
        if ((uint64_t)lba * 512 + 512 > img.size()) { xfer = NONE; return; }
        block(&img[(size_t)lba * 512], wait); lba++; reads++;
        if (!multi || (counted && --count == 0)) { xfer = NONE; counted = false; }
    }
    void command() {
        uint8_t b[5]; for (int i = 0; i < 5; i++) b[i] = (uint8_t)(csh >> (40 - 8 * i));
        if (crc7(b, 5) != (csh >> 1 & 0x7F)) { crc_errors++; return; }
        int c = b[0] & 0x3F; uint32_t a = (uint32_t)(csh >> 8);
        if (trace) fprintf(stderr, "[emmc CMD%d %08x]\n", c, a);
        bool mine = a >> 16 == rca;
        switch (c) {
        case 0: reset(); return;
        case 1: { uint32_t o = 0x40FF8080u | (++polls > 2 ? 1u << 31 : 0);
            if (polls > 2 && st == IDLE) st = READY;
            uint8_t r[6] = {0x3F, (uint8_t)(o >> 24), (uint8_t)(o >> 16), (uint8_t)(o >> 8), (uint8_t)o, 0xFF}; put(r, 6); return; }
        case 2: { static const uint8_t cid[15] = {0xFE, 1, 0x41, 'A', 'U', 'R', 'G', '1', 'E', 0x10, 0, 0, 0, 1, 0xCD}; if (st != READY) return; st = IDENT; r2(cid); return; }
        case 3: if (st != IDENT) return; rca = a >> 16; r1(c); st = STBY; return;
        case 6: r1(c); if ((a >> 24 & 3) == 3) ext[a >> 16 & 0xFF] = a >> 8; busy(40); return;
        case 7: if (!mine) { st = STBY; return; } r1(c); st = TRAN; return;
        case 8: r1(c); block(ext, 60); return;
        case 9: { if (!mine) return;
            uint8_t v[16] = {0};
            auto set = [&](int hi, int lo, uint32_t x) { for (int i = lo; i <= hi; i++, x >>= 1) if (x & 1) v[15 - i / 8] |= 1 << i % 8; };
            set(127, 126, 3); set(125, 122, 4); set(119, 112, 0x27); set(111, 104, 1); set(103, 96, 0x32); set(95, 84, 0x15);
            set(83, 80, 9); set(73, 62, 0xFFF); set(49, 47, 7); set(28, 26, 2); set(25, 22, 9);
            r2(v); return; }
        case 12: xfer = NONE; counted = false; dq.clear(); wn = -1; r1(c); busy(20); return;
        case 13: if (mine) r1(c); return;
        case 16: r1(c); return;
        case 23: count = a & 0xFFFF; counted = count != 0; r1(c); return;
        case 17: case 18: multi = c == 18; if (c == 17) counted = false; lba = a; xfer = READ; r1(c); next_read(2500); return;        // 100 us to the first byte
        case 24: case 25: multi = c == 25; if (c == 24) counted = false; lba = a; xfer = WRITE; wn = -1; r1(c); return;
        }                                                  // anything else: no answer
    }
    void rise(int cmd, uint8_t dat) {
        if (cn || !cmd) { csh = csh << 1 | (uint64_t)cmd; if (++cn == 48) { cn = 0; command(); csh = 0; } }
        if (xfer != WRITE || !dq.empty()) return;
        if (wn < 0) { if (!(dat & 1)) { wn = 0; wr.clear(); memset(wcrc, 0, sizeof wcrc); memset(rcrc, 0, sizeof rcrc); } return; }
        int len = wide() ? 512 : 4096, lanes = wide() ? 8 : 1;
        if (wn < len) {
            for (int l = 0; l < lanes; l++) wcrc[l] = crc16(wcrc[l], dat >> l & 1);
            if (wide()) wr.push_back(dat); else { bits = bits << 1 | (dat & 1); if (wn % 8 == 7) wr.push_back(bits); }
        } else if (wn < len + 16) for (int l = 0; l < lanes; l++) rcrc[l] = rcrc[l] << 1 | (dat >> l & 1);
        if (++wn <= len + 16) return;
        wn = -1;
        bool ok = !memcmp(wcrc, rcrc, sizeof wcrc);
        if (!ok) crc_errors++;
        for (uint8_t v : {1, 0, 0, ok ? 1 : 0, ok ? 0 : 1, 1}) dq.push_back(0xFE | v);        // 010 taken, 101 CRC error
        if (ok && (uint64_t)lba * 512 + 512 <= img.size()) { memcpy(&img[(size_t)lba * 512], wr.data(), 512); dirty = true; writes++; lba++; }
        busy(500);
        if (!multi || (counted && --count == 0)) { xfer = NONE; counted = false; }
    }
    void fall() {
        cmd_i = 1; if (!cq.empty()) { cmd_i = cq.front(); cq.pop_front(); }
        if (dq.empty() && xfer == READ) next_read(4);
        dat_i = 0xFF; if (!dq.empty()) { dat_i = dq.front(); dq.pop_front(); }
    }
};
