// Test of the image block alone: image_tb IN.rgb565 WIDTH HEIGHT SHRINK QUALITY OUT [STALL]
// QUALITY 0 writes the shrunk picture as RGB565. The memory answers late and in
// bursts; STALL is the percentage of clocks in which it takes no request.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <vector>
#include "Vg1r1_image.h"
#include "../sw/jpeg.h"

static Vg1r1_image *t; static std::vector<uint8_t> mem(64 << 20, 0xEE);
static std::deque<std::pair<uint64_t, uint64_t>> rd; static uint64_t cyc = 0, stray = 0; static int stall = 0; static uint32_t rnd = 1;
static const uint32_t SRC = 0x100000, DST = 0x2000000; static uint32_t dst_end = 0;
static void tick() {
    rnd = rnd * 1103515245 + 12345;
    t->m_gnt = (int)(rnd >> 16) % 100 >= stall;
    t->m_rvalid = !rd.empty() && rd.front().first <= cyc;
    if (t->m_rvalid) { t->m_rdata = rd.front().second; rd.pop_front(); }
    t->clk = 0; t->eval();
    if (t->m_req && t->m_gnt) {
        uint32_t a = t->m_addr;
        if (t->m_we) { if (a < DST || a >= dst_end) stray++; else for (int i = 0; i < 8; i++) if (t->m_be >> i & 1) mem[a + i] = t->m_wdata >> (8 * i); }
        else { uint64_t v; memcpy(&v, &mem[a & ~7u], 8); rd.push_back({cyc + 12 + (stall ? rnd >> 28 : 0), v}); }
    }
    t->clk = 1; t->eval(); cyc++;
}
static uint32_t reg(uint32_t a, bool we, uint32_t d = 0) {
    t->req = 1; t->addr = a; t->we = we; t->wdata = d; do tick(); while (!t->ack);
    uint32_t v = t->rdata; t->req = 0; tick(); return v;
}
int main(int c, char **v) {
    if (c < 7) return 2;
    int w = atoi(v[2]), h = atoi(v[3]), s = atoi(v[4]), q = atoi(v[5]); stall = c > 7 ? atoi(v[7]) : 0;
    int sl = s == 8 ? 3 : s == 4 ? 2 : s == 2 ? 1 : 0, ow = w / s, oh = h / s;
    FILE *f = fopen(v[1], "rb"); if (!f || fread(&mem[SRC], 1, (size_t)w * h * 2, f) != (size_t)w * h * 2) return 2; fclose(f);
    t = new Vg1r1_image; t->rst_n = 0; t->req = 0; for (int i = 0; i < 4; i++) tick(); t->rst_n = 1; tick();
    if (reg(0x20, 0) != 0x494D4731) return 3;
    if (q) for (int i = 0; i < 128; i++) reg(0x200 + 4 * i, 1, jpeg_recip(jpeg_step(i / 64, i % 64, q)));
    dst_end = DST + (q ? 8 << 20 : ow * oh * 2);
    uint32_t len = 0; uint64_t t0 = 0;
    for (int run = 0; run < 2; run++) {                                      // twice: nothing may be left over
        reg(0x08, 1, SRC); reg(0x0C, 1, w * 2); reg(0x10, 1, h << 16 | w); reg(0x14, 1, DST); reg(0x18, 1, q ? 8 << 20 : ow * 2);
        t0 = cyc; reg(0x00, 1, sl << 4 | (q ? 4 : 0) | 2 | 1);
        while (!t->irq && cyc - t0 < 200000000) tick();
        if (!t->irq) { fprintf(stderr, "no end\n"); return 4; }
        uint32_t n = reg(0x1C, 0); if (run && n != len) { fprintf(stderr, "second run differs\n"); return 5; } len = n;
        if (reg(0x04, 0) != 2) return 6; reg(0x04, 1, 2);
    }
    f = fopen(v[6], "wb");
    if (q) { uint8_t hd[JPEG_HEADER]; jpeg_header(hd, ow, oh, q); fwrite(hd, 1, sizeof hd, f); fwrite(&mem[DST], 1, len, f); fwrite("\xFF\xD9", 1, 2, f); }
    else fwrite(&mem[DST], 1, (size_t)ow * oh * 2, f);
    fclose(f);
    printf("%d %llu %llu\n", q ? (int)len : ow * oh * 2, (unsigned long long)(cyc - t0), (unsigned long long)stray);
    return stray ? 7 : 0;
}
