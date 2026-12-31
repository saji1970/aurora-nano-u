// A tester for the finished chip, on the gates (layout/scan.sh): memory self test, then scan
// patterns from layout/scan_faults.cpp. scan_tb VECTORS CHAIN_LENGTHS...
#include "Vscan_top.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>
static Vscan_top *t; static int bad = 0; static uint64_t clocks = 0;
static void clk() { t->clk = 0; t->eval(); t->clk = 1; t->eval(); clocks++; }
static void check(const char *what, bool ok) { printf("%s %s\n", ok ? "ok   " : "FAIL ", what); fflush(stdout); bad += !ok; }
static bool tck(bool tms, bool tdi) { t->tms = tms; t->tdi = tdi; t->tck = 0; for (int i = 0; i < 3; i++) clk(); bool o = t->tdo; t->tck = 1; for (int i = 0; i < 3; i++) clk(); return o; }
static void ir(int v) { tck(1, 0); tck(1, 0); tck(0, 0); tck(0, 0); for (int i = 0; i < 5; i++) tck(i == 4, v >> i & 1); tck(1, 0); tck(0, 0); }
static uint64_t dr(uint64_t v, int n) { uint64_t o = 0; tck(1, 0); tck(0, 0); tck(0, 0); for (int i = 0; i < n; i++) o |= (uint64_t)tck(i == n - 1, v >> i & 1) << i; tck(1, 0); tck(0, 0); return o; }

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    bool broken = getenv("BROKEN");          // one memory has a dead cell: +break=N, see layout/scan.sh
    std::vector<int> len; int total = 0, longest = 0;
    for (int i = 2; i < argc; i++) if (argv[i][0] != '+') { len.push_back(atoi(argv[i])); total += len.back(); longest = std::max(longest, len.back()); }
    t = new Vscan_top; t->rst_n = 1; t->trst_n = 1; t->tms = 1; for (int i = 0; i < 10; i++) clk();
    for (int i = 0; i < 6; i++) tck(1, 1);
    tck(0, 1);
    check("identity over JTAG", (dr(0, 32) & 0xFFFFFFFF) == 0x0A610001);
    ir(0x18); check("test register", (dr(1, 49) & 0xFF) == 0x50);
    dr(3, 49); uint64_t r; int n = 0; do { for (int i = 0; i < 2000; i++) clk(); r = dr(3, 49); } while (!(r & 8) && ++n < 60);
    printf("      memory test finished after %llu clocks, failing memories: 0x%010llx\n", (unsigned long long)clocks, (unsigned long long)(r >> 8));
    check(broken ? "the broken memory is found, and only that" : "all 41 memories are good", (r & 0xFF) == 0x5B && __builtin_popcountll(r >> 8) == broken);
    if (len.empty()) { printf("RESULT: %s\n", bad ? "FAIL" : "PASS"); return bad != 0; }
    dr(4, 49); t->tck = 0;
    // vectors: "reset in out" per line; while an answer is shifted out, the next pattern goes in
    FILE *f = fopen(argv[1], "r"); std::string in, out, was(total, '-'); std::vector<char> a(total + 1), b(total + 1); int rst, k = 0; long wrong = 0, compared = 0;
    std::vector<int> first; { int s = 0; for (int l : len) { first.push_back(s); s += l; } }
    auto shift = [&](const std::string *next) {
        t->shift = 1;
        for (int i = 0; i < longest; i++) {
            // the last flip-flop of a chain is at its output; the first bit in ends up there
            t->clk = 0; t->eval(); t->si = 0;
            for (size_t c = 0; c < len.size(); c++) {
                if (i < len[c]) { char w = was[first[c] + len[c] - 1 - i]; if (w != '-') { compared++; if ((w == '1') != (bool)(t->so >> c & 1) && ++wrong <= 100) printf("      pattern %d: flip-flop %d should be %c\n", k, first[c] + len[c] - 1 - i, w); } }
                int pos = longest - 1 - i; if (next && pos < len[c]) t->si |= ((*next)[first[c] + pos] == '1') << c;
            }
            clk();
        }
    };
    char fmt[40]; snprintf(fmt, sizeof fmt, "%%d %%%ds %%%ds", total, total);
    while (fscanf(f, fmt, &rst, a.data(), b.data()) == 3) {
        in = a.data(); out = b.data(); shift(&in);
        t->shift = 0; t->si = 0; t->rst_n = rst; clk(); t->rst_n = 1;
        was = out; k++;
    }
    shift(nullptr);
    printf("      %d patterns, %ld bits compared, %ld wrong\n", k, compared, wrong);
    check("every known answer is right", k > 0 && compared > 1000 && wrong == 0);
    t->shift = 0; dr(0, 49);
    printf("RESULT: %s\n", bad ? "FAIL" : "PASS"); return bad != 0;
}
