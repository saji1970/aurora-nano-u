// Random traffic through the bridge into LiteDRAM and its DDR3 model, compared with a copy in C++.
// Runs with several clock ratios, with restarts of the chip in the middle, then measures speed.
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <unordered_map>
#include "Vbridge_top.h"
#include "verilated.h"
static uint64_t rs = 88172645463325252ull;
static uint64_t rnd() { rs ^= rs << 13; rs ^= rs >> 7; rs ^= rs << 17; return rs; }
int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    long errors = 0;
    // half periods in ps: 31 / 100 MHz as on the board, 48 / 100, then nearly equal, faster than the memory, much slower
    static const int P[][2] = {{16129, 5000}, {10417, 5000}, {5003, 5000}, {3700, 5000}, {31000, 5000}};
    for (auto &p : P) {
        Vbridge_top *t = new Vbridge_top;
        std::unordered_map<uint32_t, uint64_t> mem;
        std::deque<uint64_t> want;
        uint64_t tc = p[0], tu = p[1];
        t->rst_n = 0; long n = 0, reads = 0, writes = 0, restarts = 0, lat = 0, words = 0, t0 = 0; int quiet = 0, phase = 0, outst = 0; long cyc = 0, sent = 0;
        bool done = false; double mbs[2] = {0, 0}; long lat1 = 0; 
        while (!done) {
            bool c = tc <= tu, u = tu <= tc; uint64_t now = c ? tc : tu;
            if (u) { t->uclk = !t->uclk; tu += p[1]; }
            if (!c) { t->eval(); continue; }
            tc += p[0]; t->clk = !t->clk;
            if (t->clk) {
                // what the chip sees just before the edge
                bool took = t->req && t->gnt && t->ready, rd = took && !t->we, rv = t->rvalid; uint64_t rdv = t->rdata;
                t->eval(); cyc++;
                if (!t->ready) { if (cyc > 20) t->rst_n = 1; continue; }
                if (rv) {
                    if (want.empty()) { if (errors++ < 5) printf("answer without a question\n"); }
                    else { if (rdv != want.front() && errors++ < 5) printf("read: %016lx, should be %016lx\n", rdv, want.front()); want.pop_front(); reads++; if (phase == 3) { mbs[0] = 0; lat1 = cyc - t0; phase = 4; } }
                }
                if (took) {
                    uint32_t a = t->addr & 0x3FFFFFF8u; uint64_t &m = mem[a];
                    if (t->we) { for (int i = 0; i < 8; i++) if (t->be >> i & 1) m = (m & ~(0xFFull << 8 * i)) | (t->wdata & (0xFFull << 8 * i)); writes++; }
                    else want.push_back(m);
                    n++;
                }
                t->restart = 0;
                if (quiet) { t->req = 0; if (--quiet == 14) want.clear(); continue; }
                if (phase == 0) {
                    if (took || !t->req) {
                        static uint32_t base = 0; static int kind = 0;
                        if (rnd() % 16 == 0) { base = rnd() & 0x3FFFFFC0u; kind = rnd() % 3; }
                        t->req = rnd() % 4 != 0 && want.size() < 16;
                        uint32_t a = kind == 0 ? base + (rnd() & 0x38) : kind == 1 ? (rnd() % 64) * 0x1008 : (uint32_t)(n * 8 % 65536);
                        t->addr = 0x80000000u | (a & 0x3FFFFFF8u); t->we = rnd() % 2; t->be = rnd() % 2 ? 0xFF : rnd(); t->wdata = rnd();
                    }
                    if (!t->we && want.size() >= 16) t->req = 0;
                    // restart: requests go on for one more clock, then the arbiter is empty for 15
                    if (n > 2000 && rnd() % 3000 == 0) { t->restart = 1; quiet = 16; restarts++; continue; }
                    if (n > 60000) { phase = 1; t->req = 0; }
                } else if (phase == 1) { if (want.empty()) { phase = 2; t->req = 1; t->we = 0; t->addr = 0x80000100u; t0 = cyc; } }
                else if (phase == 2) { if (took) { t->req = 0; t0 = cyc; phase = 3; } }
                else if (phase == 4) { phase = 5; t0 = cyc; sent = 0; words = reads; t->req = 1; t->addr = 0x80000000u; }
                else if (phase == 5) {
                    if (took) { sent++; t->addr += 8; }
                    t->req = sent < 20000 && want.size() < 16;
                    if (sent >= 20000 && want.empty()) { double s = (cyc - t0) * 2.0 * p[0] * 1e-12;
                        printf("chip %6.1f MHz, memory %5.1f MHz: %ld writes, %ld reads, %ld restarts, %ld errors; first answer after %ld clocks (%.0f ns), reading in a row %.0f MB/s\n",
                               5e5 / p[0], 5e5 / p[1], writes, reads, restarts, errors, lat1, lat1 * 2.0 * p[0] / 1000, 160000 / s / 1e6); done = true; }
                }
                if (cyc > 40000000) { printf("stuck in phase %d\n", phase); errors++; done = true; }
            }
            t->eval();
        }
        delete t;
    }
    printf(errors ? "BRIDGE: FAIL\n" : "BRIDGE: PASS\n");
    return errors != 0;
}
