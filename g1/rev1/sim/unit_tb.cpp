// Tests of the small new blocks alone (make unit-test): see sim/unit_top.sv.
#include "Vunit_top.h"
#include "verilated.h"
#include <cstdio>
#include <cstring>
#include <deque>
#include <random>
#include <string>
#include <vector>
static Vunit_top *t; static int bad = 0; static std::mt19937_64 rnd(1);
static std::vector<uint8_t> mem(1 << 16);
static std::deque<std::pair<int, uint64_t>> answers; static int now = 0;
static void clk() {
    t->clk = 0; t->eval();
    // memory with a grant now and then and answers a few clocks later
    t->m_gnt = rnd() % 3 != 0; t->eval();
    bool take = t->m_req && t->m_gnt; uint64_t d = 0; if (take) memcpy(&d, &mem[t->m_addr & 0xFFF8], 8);
    t->m_rvalid = 0; if (!answers.empty() && answers.front().first <= now) { t->m_rvalid = 1; t->m_rdata = answers.front().second; answers.pop_front(); }
    if (take) answers.push_back({now + 5, d});
    t->clk = 1; t->eval(); now++;
}
static void check(const char *what, bool ok) { printf("%s %s\n", ok ? "ok   " : "FAIL ", what); bad += !ok; }
static uint32_t reg(uint32_t a, bool we = false, uint32_t v = 0) {
    t->req = 1; t->addr = a; t->we = we; t->wdata = v; do clk(); while (!t->ack); uint32_t r = t->rdata; t->req = 0; clk(); return r;
}
static bool tck(bool tms, bool tdi) { t->tms = tms; t->tdi = tdi; t->tck = 0; for (int i = 0; i < 3; i++) clk(); bool o = t->tdo; t->tck = 1; for (int i = 0; i < 3; i++) clk(); return o; }
static void ir(int v) { tck(1, 0); tck(1, 0); tck(0, 0); tck(0, 0); for (int i = 0; i < 5; i++) tck(i == 4, v >> i & 1); tck(1, 0); tck(0, 0); }
static uint64_t dr(uint64_t v, int n) { uint64_t o = 0; tck(1, 0); tck(0, 0); tck(0, 0); for (int i = 0; i < n; i++) o |= (uint64_t)tck(i == n - 1, v >> i & 1) << i; tck(1, 0); tck(0, 0); return o; }

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    bool ok = true; int shortest = 1 << 30, longest = 0;
    // 40 power-ons without the pin's help, with random values in all flip-flops
    for (int k = 0; k < 40; k++) {
        Verilated::randReset(2); Verilated::randSeed(k + 1);
        t = new Vunit_top; t->clk = 0; t->pin_n = 1; t->hold = 0; t->trst_n = 1; t->talive = 1; t->srst_n = 0; t->eval();
        int n = 0; clk(); clk(); clk(); clk();
        while (!t->rst_n && n < 70000) { clk(); n++; }
        for (int i = 0; i < 2000; i++) { clk(); ok &= t->rst_n && t->alive; }
        shortest = std::min(shortest, n); longest = std::max(longest, n);
        if (k < 39) delete t;
    }
    check("power-on without RST_N: 40 random starts, each a full reset", ok && shortest > 65500 && longest < 65600);
    t->pin_n = 0; t->eval(); check("RST_N low resets without a clock", !t->rst_n);
    int n = 0; clk(); clk(); ok = t->alive;
    for (int i = 0; i < 30; i++) { t->pin_n = i & 1; for (int j = 0; j < 1000; j++) { clk(); ok &= !t->rst_n; } }     // a bouncing pin
    while (!t->rst_n && n < 70000) { clk(); n++; }
    check("a bouncing pin is waited out", ok && t->alive && n > 64000);
    t->hold = 1; for (int i = 0; i < 5; i++) clk(); check("held by the test port", !t->rst_n && t->alive); t->hold = 0;

    // SHA-256: test vectors of FIPS 180-4, and a longer text in two pieces
    t->srst_n = 0; clk(); clk(); t->srst_n = 1; clk();
    auto hash = [&](const std::string &m) {
        std::string p = m; p += '\x80'; while (p.size() % 64 != 56) p += '\0';
        for (int i = 7; i >= 0; i--) p += (char)((uint64_t)m.size() * 8 >> 8 * i);
        memcpy(&mem[0x1000], p.data(), p.size()); uint32_t b = p.size() / 64, first = b > 1 ? b / 2 : b;
        reg(4, true, 0x80001000); reg(8, true, first); reg(0, true, 1); while (reg(0) & 1) ;
        if (b > first) { reg(4, true, 0x80001000 + 64 * first); reg(8, true, b - first); reg(0, true, 2); while (reg(0) & 1) ; }
        std::string s; char x[9]; for (int i = 0; i < 8; i++) { snprintf(x, 9, "%08x", reg(0x20 + 4 * i)); s += x; } return s;
    };
    check("SHA-256 of nothing", hash("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
    check("SHA-256 of abc", hash("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
    check("SHA-256 of 56 bytes", hash("abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq") == "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1");
    check("SHA-256 of 112 bytes", hash("abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu") == "cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1");
    check("SHA-256 of 20,000 letters a", hash(std::string(20000, 'a')) == "cc17faaad36649c4603dda4d8ff97cb149722af0bcac0746305a2134ad2d0b97");
    check("debug lock closed after reset", !t->debug_open && (reg(12) & 1) == 0);
    reg(12, true, 1); check("lock opens", t->debug_open); reg(12, true, 2); reg(12, true, 1); check("and stays closed once fixed", !t->debug_open && reg(12) == 2);

    // memory test over JTAG
    t->fault = 0; for (int i = 0; i < 6; i++) tck(1, 1); tck(0, 1); ir(0x10); check("other instructions leave the port alone", !t->mine); ir(0x18);
    check("test register found", t->mine && (dr(0, 12) & 0xFF) == 0x50 && !t->thold);
    const char *what[] = {"good memories pass", "cell stuck at 0", "cell stuck at 1", "low address bit stuck", "high address bit stuck", "word that cannot be written",
                          "write reaches the next word", "write reaches the word before", "two data lines touch"};
    for (int f = 0; f < 9; f++) {
        t->fault = f; dr(1, 12); dr(3, 12); uint64_t r; int n = 0; do { r = dr(3, 12); n++; } while (!(r & 8) && n < 2000);
        check((std::string("memory test: ") + what[f]).c_str(), (r & 0xFF) == 0x5B && (r >> 8) == (f ? 2u : 0u) && t->thold);
    }
    dr(4, 12); check("scan mode", t->scan && t->thold); dr(0, 12); check("leaving the test", !t->scan && !t->thold);
    printf("RESULT: %s\n", bad ? "FAIL" : "PASS"); return bad != 0;
}
