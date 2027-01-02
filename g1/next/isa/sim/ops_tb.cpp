// g1x_ops against the C version in sw/glasses.h: random and extreme values, a new instruction on most clocks.
#include "Vg1x_ops.h"
#include "verilated.h"
#include <cstdio>
#include <deque>
#include <random>
#include "../sw/glasses.h"
int main() {
    Vg1x_ops d; std::mt19937_64 r(1); long n = 0, bad = 0;
    auto clk = [&] { d.clk = 0; d.eval(); d.clk = 1; d.eval(); };
    d.rst_n = 0; d.valid_i = 0; clk(); clk(); d.rst_n = 1;
    std::deque<std::pair<int, uint64_t>> pipe;   // expected result and its clock
    for (long t = 0; t < 3000000; t++) {
        d.valid_i = r() % 8 != 0; d.op_i = r() % 3;
        auto v = [&] { switch (r() % 6) { case 0: return 0ull; case 1: return ~0ull; case 2: return 0x8080808080808080ull; case 3: return 0x7F7F7F7F7F7F7F7Full; default: return (unsigned long long)r(); } };
        d.a_i = v(); d.b_i = v();
        if (d.valid_i) pipe.push_back({(int)t + 1, d.op_i == 0 ? ag_blend(d.a_i, d.b_i) : d.op_i == 1 ? ag_diff(d.a_i, d.b_i) : (uint64_t)ag_dot8(d.a_i, d.b_i)});
        clk();
        bool due = !pipe.empty() && pipe.front().first == t;
        if (d.valid_o != due) bad++;
        if (due) { n++; if (d.y_o != pipe.front().second) bad++; pipe.pop_front(); }
    }
    printf("%ld results, %ld wrong\n", n, bad); return bad || n < 1000;
}
