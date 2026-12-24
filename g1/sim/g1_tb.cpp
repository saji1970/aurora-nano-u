// Aurora G1 SoC simulation harness (Verilator).
//
//   g1sim [--load ADDR FILE]... [--max-cycles N] [--trace FILE]
//         [--send-after PROMPT LINE]... [--quiet] [--iq FILE]
//
// * DRAM model: 64 MB at 0x8000_0000, reached from the RTL through DPI-C.
// * The console UART prints to stdout; --send-after types LINE into the UART
//   the next time PROMPT appears on the console (one entry per prompt).
// * --iq plays FILE (int16 I, Q pairs, 7.68 Msps) into the 5G receiver, one sample every
//   7 clocks, over and over. Without it the receiver gets no samples.
// * The run ends when software writes the syscon (power off / test result).
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdint>
#include <string>
#include <vector>
#include <deque>
#include <chrono>
#include "Vg1_sim_top.h"
#include "verilated.h"
#include "svdpi.h"

static const uint32_t DRAM_BASE = 0x80000000u;
static const uint32_t DRAM_SIZE = 64u << 20;
static std::vector<uint8_t> dram(DRAM_SIZE, 0);

extern "C" int g1_dram_read(int a) {
    uint32_t off = (uint32_t)a - DRAM_BASE;
    if (off >= DRAM_SIZE) return 0;
    off &= ~3u;
    uint32_t v; memcpy(&v, &dram[off], 4); return (int)v;
}
extern "C" void g1_dram_write(int a, int d, int be) {
    uint32_t off = (uint32_t)a - DRAM_BASE;
    if (off >= DRAM_SIZE) return;
    off &= ~3u;
    for (int i = 0; i < 4; i++) if (be & (1 << i)) dram[off + i] = (uint8_t)((uint32_t)d >> (8 * i));
}

static void load_file(uint32_t addr, const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) { fprintf(stderr, "g1sim: cannot open %s\n", path); exit(2); }
    uint32_t off = addr - DRAM_BASE;
    size_t n = fread(&dram[off], 1, DRAM_SIZE - off, f);
    fclose(f);
    fprintf(stderr, "g1sim: loaded %s (%zu bytes) at 0x%08x\n", path, n, addr);
}

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    uint64_t max_cycles = 4000000000ull;
    FILE *trace = nullptr;
    bool quiet = false;
    std::vector<int16_t> iq;
    std::deque<std::pair<std::string, std::string>> sends;
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--load") && i + 2 < argc) {
            load_file((uint32_t)strtoul(argv[i + 1], nullptr, 0), argv[i + 2]); i += 2;
        } else if (!strcmp(argv[i], "--max-cycles") && i + 1 < argc) {
            max_cycles = strtoull(argv[++i], nullptr, 0);
        } else if (!strcmp(argv[i], "--trace") && i + 1 < argc) {
            trace = fopen(argv[++i], "w");
        } else if (!strcmp(argv[i], "--send-after") && i + 2 < argc) {
            sends.push_back({argv[i + 1], std::string(argv[i + 2]) + "\n"}); i += 2;
        } else if (!strcmp(argv[i], "--iq") && i + 1 < argc) {
            FILE *f = fopen(argv[++i], "rb");
            if (!f) { fprintf(stderr, "g1sim: cannot open %s\n", argv[i]); return 2; }
            int16_t v[2];
            while (fread(v, 2, 2, f) == 2) { iq.push_back(v[0]); iq.push_back(v[1]); }
            fclose(f);
        } else if (!strcmp(argv[i], "--quiet")) {
            quiet = true;
        }
    }

    Vg1_sim_top *top = new Vg1_sim_top;
    top->clk = 0; top->rst_n = 0; top->uart_rx_valid = 0; top->uart_rx_data = 0;
    top->rf_valid = 0; top->rf_i = 0; top->rf_q = 0;
    for (int i = 0; i < 10; i++) { top->clk = !top->clk; top->eval(); }
    top->rst_n = 1;

    std::string console_tail;      // recent console output, for prompt matching
    std::string typing;            // characters waiting to be typed
    uint64_t next_type = 0, instret = 0, cyc = 0;
    int rc = 3;
    auto t0 = std::chrono::steady_clock::now();

    size_t iq_at = 0;
    for (cyc = 0; cyc < max_cycles; cyc++) {
        top->clk = 1; top->eval();
        if (top->dbg_retire) {
            instret++;
            if (trace) fprintf(trace, "%08x\n", top->dbg_pc);
        }
        if (top->uart_tx_valid) {
            char ch = (char)top->uart_tx_data;
            if (!quiet) { fputc(ch, stdout); fflush(stdout); }
            console_tail.push_back(ch);
            if (console_tail.size() > 256) console_tail.erase(0, 128);
            if (!sends.empty() && typing.empty()) {
                const std::string &p = sends.front().first;
                if (console_tail.size() >= p.size() &&
                    console_tail.compare(console_tail.size() - p.size(), p.size(), p) == 0) {
                    typing = sends.front().second; sends.pop_front();
                    console_tail.clear(); next_type = cyc + 20000;
                }
            }
        }
        if (!iq.empty()) {
            top->rf_valid = (cyc % 7 == 0);
            if (top->rf_valid) {
                top->rf_i = iq[iq_at] & 0xFFF; top->rf_q = iq[iq_at + 1] & 0xFFF;
                iq_at = (iq_at + 2) % iq.size();
            }
        }
        // type one character every 20k cycles (the RX FIFO is 16 deep)
        top->uart_rx_valid = 0;
        if (!typing.empty() && cyc >= next_type) {
            top->uart_rx_valid = 1; top->uart_rx_data = (uint8_t)typing[0];
            typing.erase(0, 1); next_type = cyc + 20000;
        }
        if (top->poweroff) {
            uint16_t code = top->sys_code;
            rc = (code == 0x5555 || code == 0x3333) ? 0 : 1;
            fprintf(stderr, "\ng1sim: syscon code 0x%04x -> %s\n", code, rc ? "FAIL" : "PASS / power off");
            break;
        }
        top->clk = 0; top->eval();
    }
    double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
    if (cyc >= max_cycles) fprintf(stderr, "\ng1sim: stopped at max cycles\n");
    fprintf(stderr, "g1sim: %llu cycles, %llu instructions (CPI %.2f), %.1f s, %.2f M cycles/s\n",
            (unsigned long long)cyc, (unsigned long long)instret,
            instret ? (double)cyc / instret : 0.0, secs, cyc / secs / 1e6);
    if (trace) fclose(trace);
    top->final();
    delete top;
    return rc;
}
