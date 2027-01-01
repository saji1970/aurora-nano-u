// The HDMI block: the chip's picture goes in with the timing of aurora-g1r1.dts, the TMDS codes that come
// out are decoded as a screen does it, and the pictures are compared.
#include <cstdio>
#include <cstdlib>
#include <vector>
#include "Vg1r1_hdmi.h"
#include "verilated.h"
static uint16_t pix(int f, int x, int y) { return (uint16_t)(x * 2654435761u + y * 40503u * 7919u + f * 12345u) >> 0; }
static int dec(int q) { int d = q & 0xFF; if (q >> 9 & 1) d ^= 0xFF; int r = d & 1; for (int i = 1; i < 8; i++) r |= (((d >> i ^ d >> (i - 1)) & 1) ^ !(q >> 8 & 1)) << i; return r; }
static int ctl(int q) { return q == 0x354 ? 0 : q == 0x0AB ? 1 : q == 0x154 ? 2 : q == 0x2AB ? 3 : -1; }
int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    Vg1r1_hdmi *t = new Vg1r1_hdmi; long errors = 0;
    uint64_t tc = 20, tp = 27;                 // half periods 20 and 40*... : 48 to 25.2 is 40 to 21, so 21 and 40
    t->on = 1; t->rst_n = 0; t->prst_n = 0;
    int px = 123, py = 321, half = 0, f = 0;   // the chip starts anywhere in its picture
    int ox = -1, oy = 0, good = 0, pictures = 0; bool vs_d = true, de_d = false, hs_d = true, sync = false; long in_frame = 0, bal[3] = {0, 0, 0}, worst = 0, since = 0, period = 0;
    std::vector<uint16_t> got(640 * 480); long got_n = 0; int lines = 0;
    for (long n = 0; pictures < 6 && n < 60000000; n++) {
        bool c = tc <= tp, p = tp <= tc;
        if (c) { t->clk = !t->clk; tc += 21; } if (p) { t->pclk = !t->pclk; tp += 40; }
        if (n == 200) t->rst_n = t->prst_n = 1;
        t->eval();
        if (c && t->clk) {                      // pins change after the edge, pixel clock low then high
            half ^= 1;
            if (half) { if (++px == 800) { px = 0; if (++py == 500) { py = 0; f++; } } t->sck = 0; t->de = px < 640 && py < 400; t->vsync = py >= 410 && py < 412; t->rgb = t->de ? pix(f, px, py) : 0xFFFF; }
            else t->sck = 1;
            t->eval();
        }
        if (p && t->pclk && t->prst_n) {
            int q[3] = {t->tmds_b, t->tmds_g, t->tmds_r}, k = ctl(q[0]); bool de = k < 0;
            for (int i = 0; i < 3; i++) { if (!de) bal[i] = 0; else { bal[i] += 2 * __builtin_popcount(q[i]) - 10; if (labs(bal[i]) > worst) worst = labs(bal[i]); } }
            since++;
            bool hs = de ? hs_d : k & 1, vs = de ? vs_d : k >> 1 & 1;
            if (de) { int r = dec(q[2]), g = dec(q[1]), b = dec(q[0]); if (got_n < 640 * 480) got[got_n] = (r >> 3) << 11 | (g >> 2) << 5 | b >> 3; got_n++; }
            if (!vs && vs_d) {                  // a new picture
                if (got_n == 640 * 480 && since == 800 * 525) {
                    long bad = 0; int ff = -1;
                    for (int c = f - 2; c <= f; c++) if (got[40 * 640 + 5] == pix(c, 5, 0) && got[40 * 640 + 77] == pix(c, 77, 0)) ff = c;
                    for (int y = 0; y < 480; y++) for (int x = 0; x < 640; x++) bad += got[y * 640 + x] != (y < 40 || y >= 440 ? 0 : pix(ff, x, y - 40));
                    printf("picture %d: %ld wrong pixels of 307200\n", ff, bad); pictures++; errors += bad;
                } else { printf("not yet steady: %ld pixels, %ld clocks\n", got_n, since); if (pictures) errors++; if (++good > 4) { errors++; break; } }
                got_n = 0; since = 0;
            }
            vs_d = vs; hs_d = hs;
        }
    }
    if (pictures < 6) errors++;
    printf("ones and zeros on a wire differ by at most %ld\nHDMI: %s\n", worst, errors ? "FAIL" : "PASS");
    return errors != 0;
}
