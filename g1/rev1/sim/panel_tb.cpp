// The display port alone (make panel-test): random settings, pictures and RAM delays. A
// display that only knows the settings decodes the pins, and every byte must be the one
// that this program works out from the picture.
#include "Vg1r1_panel.h"
#include "verilated.h"
#include <cstdio>
#include <cstring>
#include <deque>
#include <random>
#include <vector>
static Vg1r1_panel *t; static std::mt19937 rnd(7);
static std::vector<uint8_t> mem(1 << 20);
static std::deque<std::pair<long, uint64_t>> answers; static long now = 0; static int slow = 1;

struct Seen { uint8_t b; bool quad, dc, first; bool operator==(const Seen &o) const { return b == o.b && quad == o.quad && dc == o.dc && first == o.first; } };
struct Lines {                                     // the other end of the wires
    int cpol = 1, cpha = 1, lsb = 0, map = 0xE4; bool cs = true, sck = true; int bits = 0; uint8_t in = 0; bool first = true;
    std::vector<Seen> seen; long bad = 0, cs_up = 0, shortest_gap = 1 << 30; std::deque<uint8_t> answer; int out = 0, out_bits = 0; bool answer_d0 = false, reading = false; long edge = 0, half = 1 << 30;
    static uint8_t turn(uint8_t b) { uint8_t r = 0; for (int i = 0; i < 8; i++) r |= (b >> i & 1) << (7 - i); return r; }
    void drive(bool quad) {                        // next answer bit or four of them
        if (!out_bits) { if (answer.empty()) { t->disp_d_i = rnd() & 15; return; } out = answer.front(); answer.pop_front(); if (lsb) out = turn(out); out_bits = 8; }
        if (quad) { int n = out >> 4 & 15, d = 0; for (int i = 0; i < 4; i++) d |= (n >> (map >> 2 * i & 3) & 1) << i; t->disp_d_i = d; out <<= 4; out_bits -= 4; }
        else { int b = out >> 7 & 1; t->disp_d_i = answer_d0 ? b | (!b) << 1 : b << 1 | !b; out <<= 1; out_bits--; }
    }
    void step(bool quad_now) {
        bool c = t->disp_cs_n, k = t->disp_sck, lead = cpol == cpha;      // lead: sampled when SCK rises
        if (c != cs) {
            if (k != (bool)cpol) bad++;
            if (c) { if (bits) bad++; cs_up = now; } else { shortest_gap = std::min(shortest_gap, now - cs_up); first = true; bits = 0; out_bits = 0; if (!cpha) drive(quad_now); }
        } else if (k != sck) {
            if (c) bad++;
            half = std::min(half, now - edge);
            if (k == lead) {
                bool q = t->disp_d_oe == 15 || quad_now; int d = t->disp_d_o;
                if (q) { int n = 0; for (int i = 0; i < 4; i++) n |= (d >> i & 1) << (map >> 2 * i & 3); in = in << 4 | n; bits += 4; } else { in = in << 1 | (d & 1); bits++; }
                if (!q && ((t->disp_d_oe & 14) != 12 || !(d & 8))) bad++;
                if (bits == 8) { bits = 0; seen.push_back({lsb ? turn(in) : in, q, q || (d >> 2 & 1), first}); first = false; }
            } else drive(quad_now);
        }
        if (k != sck) edge = now;
        cs = c; sck = k;
    }
} dev;
static bool quad_now = false; static long dir_bad = 0;
static void clk() {
    t->clk = 0; t->eval();
    t->m_gnt = rnd() % slow == 0; t->eval();
    if (t->m_req && t->m_gnt) { uint64_t d; memcpy(&d, &mem[t->m_addr & 0xFFFF8], 8); answers.push_back({now + 5 + rnd() % (4 * slow), d}); }
    t->m_rvalid = 0; if (!answers.empty() && answers.front().first <= now) { t->m_rvalid = 1; t->m_rdata = answers.front().second; answers.pop_front(); }
    t->clk = 1; t->eval(); now++; dev.step(quad_now);
    // the direction signal: up before the chip drives D1 (with the first byte of a transfer: at the latest with it), down after it
    static bool dir_d = false, oe_d = false; bool oe = t->disp_d_oe >> 1 & 1;
    if ((oe && !t->disp_dir) || (oe && !oe_d && !dir_d && !dev.first) || (!t->disp_dir && dir_d && oe_d)) dir_bad++;
    if (t->disp_dir && !oe && !oe_d && dev.reading) dir_bad++;      // one clock after D1 is let go, no longer
    dir_d = t->disp_dir; oe_d = oe;
}
static uint32_t reg(uint32_t a, bool we = false, uint32_t v = 0) { t->req = 1; t->addr = a; t->we = we; t->wdata = v; do clk(); while (!t->ack); uint32_t r = t->rdata; t->req = 0; clk(); return r; }
static bool idle() { for (int i = 0; i < 4000000; i++) if (!(reg(4) & 1)) return true; return false; }

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv); Verilated::randReset(2);
    t = new Vg1r1_panel; t->clk = 0; t->rst_n = 0; t->req = 0; t->disp_d_i = 0; for (int i = 0; i < 5; i++) { t->clk = 0; t->eval(); t->clk = 1; t->eval(); }
    t->rst_n = 1; for (auto &b : mem) b = rnd();
    int fails = 0; long bytes = 0; const int N = argc > 1 ? atoi(argv[1]) : 3000;
    if (reg(0x24) != 0x504E4C32) { printf("FAIL identity\n"); fails++; }
    for (int k = 0; k < N && fails < 10; k++) {
        int mode = rnd() & 3, lsb = rnd() & 1, div = rnd() % 4, fmt = rnd() & 3, swap = rnd() & 1, peak = rnd() & 1, quad = rnd() & 1, gap = rnd() % 60, lead = rnd() & 15;
        int p[4] = {0, 1, 2, 3}; std::shuffle(p, p + 4, rnd); int map = p[0] | p[1] << 2 | p[2] << 4 | p[3] << 6; if (k % 4 == 0) map = 0xE4;
        int w = 4 * (1 + rnd() % 20), h = 1 + rnd() % 6, stride = (w * 2 + 7) / 8 * 8 + 8 * (rnd() % 4); uint32_t base = (rnd() % 60000) * 8;
        int hlen = rnd() % 9, hq = rnd() & 255, hc = rnd() & 255, alen = rnd() % 5, aq = rnd() & 1, ac = rnd() & 15, clen = rnd() & 3, cval = rnd() & 255;
        uint32_t h0 = rnd(), h1 = rnd(), af = rnd(); slow = 1 + rnd() % (k % 3 ? 3 : 40);
        reg(0x14, true, (mode & 1) | (mode >> 1) << 1 | lsb << 2 | (k & 1) << 3 | map << 8 | gap << 16 | lead << 24); clk(); clk();
        dev.cpha = mode & 1; dev.cpol = mode >> 1; dev.lsb = lsb; dev.map = map; dev.sck = t->disp_sck; dev.seen.clear(); dev.bad = 0; dir_bad = 0; dev.shortest_gap = dev.half = 1 << 30; dev.cs_up = now - 1000; dev.answer.clear(); dev.answer_d0 = false; quad_now = false;
        uint32_t ctrl = quad << 2 | peak << 3 | fmt << 4 | swap << 6 | div << 8;
        reg(0x08, true, base); reg(0x0C, true, stride); reg(0x10, true, h << 16 | w); reg(0x18, true, h0); reg(0x28, true, h1); reg(0x2C, true, hlen | hq << 8 | hc << 16);
        reg(0x30, true, af); reg(0x34, true, alen | aq << 3 | ac << 4 | clen << 8 | cval << 16);
        uint32_t before = reg(0x20); reg(0, true, ctrl | 1 | 2);
        if (!idle()) { printf("FAIL %d: port stuck\n", k); fails++; break; }
        std::vector<Seen> want; bool first = true;
        auto put = [&](uint8_t b, bool q, bool dc) { want.push_back({b, q, q || dc, first}); first = false; };
        for (int i = 0; i < hlen; i++) put((i < 4 ? h0 >> 8 * i : h1 >> 8 * (i - 4)), hq >> i & 1, !(hc >> i & 1));
        for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
            auto at = [&](int xx) { uint16_t v; memcpy(&v, &mem[(base + y * stride + 2 * xx) & 0xFFFFF], 2); return v; };
            auto rgb = [&](int xx) { int v = at(xx), r = v >> 11, g = v >> 5 & 63, b = v & 31; return std::array<int, 3>{r << 3 | r >> 2, g << 2 | g >> 4, b << 3 | b >> 2}; };
            auto grey = [&](int xx) { auto c = rgb(xx); return peak ? std::max(c[0], std::max(c[1], c[2])) : (c[0] * 77 + c[1] * 150 + c[2] * 29) >> 8; };
            if (fmt == 0) { if (x & 1) { int l = grey(x - 1) >> 4, r = grey(x) >> 4; put(swap ? r << 4 | l : l << 4 | r, quad, 1); } }
            else if (fmt == 1) put(grey(x), quad, 1);
            else if (fmt == 2) { put(swap ? at(x) & 255 : at(x) >> 8, quad, 1); put(swap ? at(x) >> 8 : at(x) & 255, quad, 1); }
            else { auto c = rgb(x); put(c[swap ? 2 : 0], quad, 1); put(c[1], quad, 1); put(c[swap ? 0 : 2], quad, 1); }
        }
        for (int i = 0; i < clen; i++) put(cval, quad, 1);
        first = true; for (int i = 0; i < alen; i++) put(af >> 8 * i, aq, !(ac >> i & 1));
        bytes += want.size();
        const char *e = nullptr; size_t at = 0;
        if (dev.seen.size() != want.size()) e = "number of bytes";
        else for (; at < want.size(); at++) if (!(dev.seen[at] == want[at])) { e = "a byte"; break; }
        if (!e && dev.bad) e = "the lines";
        if (!e && alen && dev.shortest_gap < gap + 1) e = "the pause";
        if (!e && dev.half < div + 1) e = "SCK too fast";
        if (!e && (dir_bad || t->disp_dir_en != (k & 1))) e = "the direction signal";
        if (!e && (reg(0x20) != before + 1 || !t->irq)) e = "counter or interrupt";
        reg(4, true, 2); if (!e && t->irq) e = "interrupt stays";
        // single bytes, with an answer
        for (int j = 0; j < 4 && !e; j++) {
            bool q = rnd() & 1, rel = rnd() & 1, d0 = rnd() & 1, keep = j < 3, cmd = rnd() & 1; uint8_t b = rnd(), a = rnd(); size_t n = dev.seen.size();
            if (!q && !rel) d0 = false;
            if (q) rel = true;                          // four lines carry one way at a time
            quad_now = q; dev.answer_d0 = d0; dev.answer.push_back(a);
            // in modes 0 and 2 the display puts out the first bit when it is selected or after the last byte
            if (!dev.cpha && j) { dev.out_bits = 0; dev.drive(q); }
            reg(0x1C, true, b | keep << 8 | cmd << 9 | q << 10 | rel << 11 | d0 << 12);
            dev.reading = !q || rel; if (!idle()) e = "stuck in a byte"; dev.reading = false;
            if (!e && dir_bad) e = "the direction signal, bytes"; if (e) ;
            else if ((uint8_t)reg(0x1C) != a) { e = "an answer"; at = j; }
            else if (dev.seen.size() != n + 1 || (!rel && (dev.seen[n].b != b || dev.seen[n].dc == cmd))) e = "a byte from software";
            else if (t->disp_cs_n == keep) e = "select";
            dev.answer.clear(); dev.out_bits = 0;
        }
        if (dev.bad && !e) e = "the lines, bytes";
        if (e) { printf("FAIL %d: %s (at %zu, %zu of %zu bytes) mode %d lsb %d div %d fmt %d swap %d quad %d map %02x hlen %d clen %d alen %d\n", k, e, at, dev.seen.size(), want.size(), mode, lsb, div, fmt, swap, quad, map, hlen, clen, alen); fails++; }
    }
    printf("display port: %d random settings, %ld bytes, %d wrong\n%s\n", N, bytes, fails, fails ? "FAIL" : "PASS");
    return fails != 0;
}
