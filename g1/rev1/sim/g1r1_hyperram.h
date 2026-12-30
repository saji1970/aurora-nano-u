// Model of the two RAM chips (Infineon S80KS5122: HyperBus, 64 MB, two dies),
// at the level of the pins. step() is called four times per bus clock, 5 ns
// apart. It also checks the rules a real chip depends on; each violation is
// counted and the first ones are printed at the end. While the boot ROM tries out its
// delay settings, wrong ones break rules all the time: a chip then stores garbage or ignores
// the command. Each new set-up starts the count again, so what counts is the final setting.
#pragma once
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

struct HyperRam {
    std::vector<uint8_t> &mem;               // 128 MB, chip 0 first
    int  delay = 0;                          // quarter periods from CK to data, 0 or 1 (5 ns)
    uint64_t t = 0, errors = 0, bursts = 0, bytes = 0, longest = 0;
    uint8_t dq_i = 0; bool rwds_i = false;   // what the controller sees
    explicit HyperRam(std::vector<uint8_t> &m) : mem(m) {}

    uint64_t trying = 0, setups = 0; std::string log; bool spoiled = false;
    void bad(const char *what) { char l[120]; if (errors++ < 10) { snprintf(l, sizeof l, "g1r1sim: RAM rule broken at %llu ns: %s\n", (unsigned long long)t * 5, what); log += l; } spoiled = true; }

    struct Chip { uint16_t cr0[2] = {0x8F2F, 0x8F2F}; } chip[2];
    int  sel = -1, edge = 0; uint64_t t_sel = 0, t_free = 0, t_rst = 0, ca = 0; bool in_rst = true, ck_d = false, lost = false;
    uint8_t dq_p = 0, rw_p = 0;
    uint8_t dq_n = 0; bool rwds_n = false, drive_n = false, drive = false;

    static int latency(uint16_t cr0) { switch (cr0 >> 4 & 15) { case 14: return 3; case 15: return 4; case 0: return 5; case 1: return 6; case 2: return 7; default: return -1; } }

    void step(bool rst_n, int cs_n, bool ck, bool dq_oe, uint8_t dq, bool rw_oe, bool rw) {
        t++;
        if (delay) { dq_i = dq_n; rwds_i = rwds_n; drive = drive_n; }
        if (!rst_n) {
            if (!in_rst) { t_rst = t; setups++; trying += errors; errors = 0; log.clear(); }
            in_rst = true; sel = -1; for (auto &c : chip) c.cr0[0] = c.cr0[1] = 0x8F2F;
        } else if (in_rst) { in_rst = false; t_rst = t; }
        if (cs_n == 0) bad("both chips selected");
        int now = cs_n == 2 ? 0 : cs_n == 1 ? 1 : -1;
        if (now != sel) {
            if (now >= 0) {
                if (sel >= 0) bad("no pause between chips");
                if (in_rst || t - t_rst < 150000 / 5) bad("access within 150 us of reset");
                if (t - t_free < 7) bad("less than 35 ns between accesses");
                if (ck) bad("clock high at select");
                t_sel = t; edge = 0; ca = 0; bursts++; spoiled = false; rwds_n = true; drive_n = false;   // RWDS high: double latency
            } else {
                if ((t - t_sel) * 5 > 4000) bad("selected for more than 4 us");
                if (t - t_sel > longest) longest = t - t_sel;
                if (edge & 1) bad("odd number of clock edges");
                t_free = t; rwds_n = false; drive_n = false;
            }
            sel = now;
        }
        if (ck != ck_d && sel >= 0) {
            if (ck != !(edge & 1)) bad("clock edge out of order");
            on_edge(dq_oe, dq, rw_oe, rw);
            edge++;
        }
        if (dq_oe && drive) bad("both sides drive the data lines");
        ck_d = ck; dq_p = dq; rw_p = rw;
        if (!delay) { dq_i = dq_n; rwds_i = rwds_n; drive = drive_n; }
    }

    uint8_t noise() { return (uint8_t)(t * 0x9E3779B97F4A7C15ull >> 40); }
    void sample(bool oe, uint8_t &dq, bool rw) {
        if (!oe) bad("data lines not driven");
        if (dq != dq_p || rw != rw_p) { bad("data changed within 5 ns before a clock edge"); dq = noise(); }
    }
    void on_edge(bool dq_oe, uint8_t dq, bool rw_oe, bool rw) {
        if (edge < 6) { sample(dq_oe, dq, rw); ca = ca << 8 | dq; if (edge == 5) rwds_n = false; return; }
        if (edge == 6) lost = spoiled;                          // the command itself was garbage
        if (lost) return;
        bool read = ca >> 47 & 1, reg = ca >> 46 & 1;
        uint32_t word = (uint32_t)((ca >> 16 & 0x1FFFFFFF) << 3 | (ca & 7));
        int die = word >> 24 & 1;
        if (reg && !read) {                                    // register write: data at once
            if (edge > 7) { bad("register write too long"); return; }
            sample(dq_oe, dq, rw);
            if (rw_oe) bad("RWDS driven in a register write");
            uint16_t &r = chip[sel].cr0[die];
            if ((word & 0xFFFFFF) != 0x800) { bad("unknown register"); return; }
            r = edge == 6 ? (uint16_t)((r & 0x00FF) | dq << 8) : (uint16_t)((r & 0xFF00) | dq);
            if (edge == 7 && (latency(r) < 0 || !(r >> 3 & 1))) bad("bad latency setting");
            return;
        }
        if (!(ca >> 45 & 1)) { bad("wrapped burst"); return; }
        int first = 2 * (2 + 2 * latency(chip[sel].cr0[die]));  // the count starts with the third clock
        if (edge < first) return;
        uint32_t n = edge - first, a = word * 2 + n;
        if ((a >> 25) != (word >> 24)) { bad("burst runs into the other die"); return; }
        if (read) {
            drive_n = true; rwds_n = !(n & 1);
            if (reg) { uint16_t id = die ? 0x4F86 : 0x0F86; dq_n = n & 1 ? id & 0xFF : id >> 8; }
            else dq_n = mem[(size_t)sel << 26 | (a & 0x3FFFFFF)];
        } else {
            sample(dq_oe, dq, rw);
            if (!rw_oe) bad("RWDS not driven in a write");
            if (!rw) mem[(size_t)sel << 26 | (a & 0x3FFFFFF)] = dq;
        }
        bytes++;
    }
};
