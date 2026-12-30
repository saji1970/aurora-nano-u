// Runs a network on the simulated NPU2 for a series of inputs.
//   npu2sim IMAGE LIST IN_ADDR IN_BYTES INPUTS OUT_ADDR OUT_BYTES OUTPUTS [BYTES_PER_CLOCK LATENCY]
// IMAGE is loaded at address 0, LIST is the command list. INPUTS holds the inputs
// one after the other, OUTPUTS gets the results. With the RAM chips of the board
// (hyper build) the last two arguments are not used.
#include <cstdio>
#include <cstdlib>
#include <deque>
#include <vector>
#include "Vnpu2_sim_top.h"
#include "g1r1_hyperram.h"
#if VM_TRACE
#include "verilated_vcd_c.h"          // TRACE=file in the environment: signal activity for the power estimate, 100 clocks out of every 10,000 of the run
#endif
static std::vector<uint8_t> slurp(const char *p) {
    FILE *f = fopen(p, "rb"); if (!f) { perror(p); exit(2); }
    std::vector<uint8_t> v; uint8_t b[65536]; size_t n; while ((n = fread(b, 1, sizeof b, f)) > 0) v.insert(v.end(), b, b + n); fclose(f); return v;
}
int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);                 // the RAM model reads its settings from here
    if (argc < 9) { fprintf(stderr, "usage: see npu2_tb.cpp\n"); return 2; }
    std::vector<uint8_t> mem(128u << 20, 0), img = slurp(argv[1]), in = slurp(argv[5]);
    memcpy(mem.data(), img.data(), img.size());
    uint32_t list = strtoul(argv[2], 0, 0), ia = strtoul(argv[3], 0, 0), ib = strtoul(argv[4], 0, 0), oa = strtoul(argv[6], 0, 0), ob = strtoul(argv[7], 0, 0);
    double bpc = argc > 9 ? atof(argv[9]) : 8, room = 0; unsigned lat = argc > 10 ? atoi(argv[10]) : 10;
    HyperRam ram(mem); auto *t = new Vnpu2_sim_top; uint64_t cyc = 0, rd = 0, wr = 0;
#if VM_TRACE
    Verilated::traceEverOn(true); VerilatedVcdC vcd; uint64_t vt = 0; const char *vf = getenv("TRACE"); t->trace(&vcd, 99); if (vf) vcd.open(vf);
    auto sample = [&] { if (vf && t->rst_n && cyc % 10000 >= 5000 && cyc % 10000 < 5100) vcd.dump(vt += 10000); };
#endif
    std::deque<std::pair<uint64_t, uint64_t>> q;                 // answer time, data
    auto qstep = [&] { ram.step(t->ram_rst_n, t->ram_cs_n, t->ram_ck, t->ram_dq_oe, t->ram_dq_o, t->ram_rwds_oe, t->ram_rwds_o); t->ram_dq_i = ram.dq_i; t->ram_rwds_i = ram.rwds_i; };
    auto quarter = [&](int l) { if (HYPER) { qstep(); t->phase = l; t->eval(); qstep(); } };
    auto tick = [&] {
        // plain port: BYTES_PER_CLOCK on average, answers after LATENCY clocks
        if (!HYPER) {
            room = room + bpc > 64 ? 64 : room + bpc;
            t->p_gnt = room >= 8 && q.size() < 32;
            t->p_rvalid = !q.empty() && q.front().first <= cyc; if (t->p_rvalid) { t->p_rdata = q.front().second; q.pop_front(); }
        }
        t->eval();
        if (!HYPER && t->p_req && t->p_gnt) {
            room -= 8; uint32_t a = t->p_addr & 0x7FFFFF8;
            if (t->p_we) { uint64_t v = t->p_wdata; memcpy(&mem[a], &v, 8); wr += 8; } else { uint64_t v; memcpy(&v, &mem[a], 8); q.push_back({cyc + lat, v}); rd += 8; }
        }
        t->clk = 1; t->eval();
#if VM_TRACE
        sample();
#endif
        quarter(1); t->clk = 0; t->eval(); quarter(0);
#if VM_TRACE
        sample();
#endif
        cyc++;
    };
    auto reg = [&](bool we, uint32_t a, uint32_t v) { t->req = 1; t->we = we; t->addr = a; t->wdata = v; do tick(); while (!t->ack); uint32_t r = t->rdata; t->req = 0; tick(); return r; };
    t->rst_n = 0; for (int i = 0; i < 10; i++) tick(); t->rst_n = 1;
    if (HYPER) for (int i = 0; i < 9000; i++) tick();
    if (reg(0, 0x14, 0) != 0x4E505532) { puts("no NPU2"); return 1; }
    FILE *o = fopen(argv[8], "wb"); int bad = 0;
    for (size_t n = 0; n + ib <= in.size(); n += ib) {
        memcpy(&mem[ia], &in[n], ib); memset(&mem[oa], 0xEE, ob);
        uint64_t b0 = HYPER ? ram.bytes : rd + wr;
        reg(1, 0x08, list); reg(1, 0x00, 3);
        uint64_t end = cyc + 50000000; while (!t->irq && cyc < end) tick();
        uint32_t s = reg(0, 0x04, 0); if (s != 2) { printf("stopped with status %u\n", s); bad = 1; break; }
        uint32_t c = reg(0, 0x0C, 0), act = reg(0, 0x10, 0); reg(1, 0x04, 6); reg(1, 0x00, 0);
        for (int i = 0; i < 100; i++) tick();                      // the last writes leave the RAM controller's queue
        printf("run %zu: %u clocks, multipliers active %u, RAM bytes %llu\n", n / ib, c, act, (unsigned long long)((HYPER ? ram.bytes : rd + wr) - b0));
        fwrite(&mem[oa], 1, ob, o);
    }
    fclose(o);
#if VM_TRACE
    if (vf) vcd.close();
#endif
    if (ram.errors) { printf("RAM rule violations: %llu\n", (unsigned long long)ram.errors); bad = 1; }
    return bad;
}
