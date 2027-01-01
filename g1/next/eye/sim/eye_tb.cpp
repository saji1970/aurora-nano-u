// The eye with a simulated camera.
//   eyesim EYE.BIN CFG PICTURES OUT CLOCKS_PER_PIXEL BLANK_CLOCKS EVERY AFTER RECORD(0/1/2/3) RAM_STALL
// RECORD 2: software asks for people uncovered, the switch is off. 3: the switch is on, too.
// EYE.BIN: words for LOAD. PICTURES: RGB565, 320 x 240 each; shown one after the other, plus one more
// at the end. OUT.map: the map after each release. OUT.photo: photos as they arrived in RAM.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>
#include "Vg1n_eye.h"
#include "Vg1n_eye___024root.h"
static std::vector<uint8_t> slurp(const char *p) { FILE *f = fopen(p, "rb"); if (!f) { perror(p); exit(2); } std::vector<uint8_t> v; uint8_t b[65536]; size_t n; while ((n = fread(b, 1, sizeof b, f)) > 0) v.insert(v.end(), b, b + n); fclose(f); return v; }
#define S(x) t->rootp->g1n_eye__DOT__##x
int main(int c, char **v) {
    Verilated::commandArgs(c, v); auto *t = new Vg1n_eye; auto net = slurp(v[1]), pic = slurp(v[3]);
    uint32_t cfg = strtoul(v[2], 0, 0); int cpp = atoi(v[5]), blank = atoi(v[6]), every = atoi(v[7]), after = atoi(v[8]), record = atoi(v[9]), stall = atoi(v[10]);
    uint64_t cyc = 0, mr = 0, mw = 0, rr = 0, rw = 0, act = 0, pb = 0, busy = 0, dark = 0; std::vector<uint8_t> ram(1 << 20, 0xEE); bool count = false;
    const uint32_t PH = 0x40000;
    auto tick = [&] {
        t->p_gnt = !stall || rand() % stall == 0; t->eval();
        if (t->p_req && t->p_gnt) { uint64_t d = t->p_wdata; if (t->p_addr + 8 <= ram.size()) memcpy(&ram[t->p_addr], &d, 8); pb += 8; }
        if (count) { if (S(e_mem) && S(m_gnt)) (S(mem_we) ? mw : mr)++; rr += S(ring_re); rw += S(ring_we); act += S(u_npu__DOT__i_go); busy += S(u_npu__DOT__st) != 0; }
        if ((t->p_req) && !t->lamp && !S(last_in) && S(fw) == S(fr)) dark++;
        t->clk = 1; t->eval(); t->clk = 0; t->eval(); cyc++; };
    auto reg = [&](bool we, uint32_t a, uint32_t d) { t->req = 1; t->we = we; t->addr = a; t->wdata = d; do tick(); while (!t->ack); uint32_t r = t->rdata; t->req = 0; tick(); return r; };
    t->rst_n = 0; for (int i = 0; i < 8; i++) tick(); t->rst_n = 1; tick();
    if (reg(0, 0x1C, 0) != 0x45594531) { puts("no eye"); return 1; }
    for (size_t i = 0; i + 8 <= net.size(); i += 8) { uint32_t w[2]; memcpy(w, &net[i], 8); reg(1, 8, w[0]); reg(1, 12, w[1]); }
    reg(1, 0x10, cfg); for (int i = 0; i < 400; i++) tick();
    reg(1, 8, 0xDEADBEEF); reg(1, 12, 0xDEADBEEF);                 // must have no effect now
    printf("net"); for (int i = 0; i < 8; i++) printf(" %08x", reg(0, 0x20 + 4 * i, 0)); puts("");
    printf("loaded after %llu clocks\n", (unsigned long long)cyc);
    reg(1, 0x14, PH); reg(1, 4, 0xA3); reg(1, 0, 1 | every << 8 | after << 12);
    std::string o = v[4]; FILE *fm = fopen((o + ".map").c_str(), "wb"), *fp = fopen((o + ".photo").c_str(), "wb");
    size_t P = 320 * 240 * 2, n = pic.size() / P; count = true; int bad = 0, looks = 0;
    for (size_t k = 0; k <= n; k++) for (int e = 0; e < every && !(k == n && e); e++) {
        const uint16_t *p = (const uint16_t *)&pic[(k < n ? k : n - 1) * P];
        if (record && e == 0) { t->allow_key = record != 2 && record != 1; reg(1, 0, (record > 1 ? 7 : 3) | every << 8 | after << 12); }
        uint64_t b0 = busy, c0 = cyc;
        looks += e == 0; t->cam_sof = 1; tick(); t->cam_sof = 0; for (int i = 0; i < 8; i++) tick(); t->allow_key = 0;
        if (after < every ? e == after : k > 0 && e == 0) {
            uint32_t m[10]; bool irq = t->irq; for (int i = 0; i < 10; i++) m[i] = reg(0, 0x80 + 4 * i, 0); fwrite(m, 4, 10, fm);
            int f = 0; for (int i = 0; i < 10; i++) f += __builtin_popcount(m[i]); if (irq != (f > 0)) { puts("interrupt wrong"); bad = 1; } reg(1, 4, 1);
        }
        for (int i = 0; i < 76800; i++) { t->cam_valid = 1; t->cam_pixel = p[i]; tick(); t->cam_valid = 0; t->cam_pixel = 0; for (int j = 1; j < cpp; j++) tick(); }
        for (int i = 0; i < 700; i++) tick();
        uint32_t s = reg(0, 4, 0);
        if (record && e == 0) { if ((s & 0x12) != 2 || (s >> 6 & 1) != (record == 3)) { printf("photo status %x\n", s); bad = 1; } uint32_t h[8]; for (int i = 0; i < 8; i++) h[i] = reg(0, 0x40 + 4 * i, 0); fwrite(&ram[PH], 1, 128 + P, fp); fwrite(h, 4, 8, fp); reg(1, 4, 2); }
        uint64_t end = cyc + blank; while (cyc < end) tick();
        if (e == 0 && k < n) printf("picture %zu: overrun %d, engine busy %llu clocks so far\n", k, S(overrun), (unsigned long long)(busy)); (void)b0; (void)c0;
        if (k == n) break;
    }
    fclose(fm); fclose(fp);
    printf("totals: %d looks (the last picture is looked at once more or cut short), RAM bytes %llu, eye memory reads %llu writes %llu (8 bytes each), ring reads %llu writes %llu, multiplier clocks %llu, engine busy %llu\n", looks, (unsigned long long)pb, (unsigned long long)mr, (unsigned long long)mw, (unsigned long long)rr, (unsigned long long)rw, (unsigned long long)act, (unsigned long long)busy);
    if (dark) { printf("output without lamp: %llu\n", (unsigned long long)dark); bad = 1; }
    return bad;
}
