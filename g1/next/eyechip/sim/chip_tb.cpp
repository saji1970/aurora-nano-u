// The eye chip, driven only through its pins: an SPI host, a camera with its I2C port, a lamp, the wearer's switch.
//   chipsim NET LOCK(hex) PICTURES OUT [+fuses=FILE] [name=value ...]
// PICTURES: 640 x 480 bytes each, as they come from behind the colour filter; each is shown for `every` camera pictures.
//   n       how many pictures are looked at          photo   0 none, 1 covered, 2 software asks for people, 3 and the switch is held
//   lamp    ok, dead, tied (sense always high), dies (during the photo)
//   deaf=1  the camera does not answer on I2C        short=1 one line of each camera picture has 639 pixels
//   cut=1   every camera picture ends after 300 lines   lines, line  timing: 500 lines of 800 pixels are 20 pictures/s
// OUT.log: what the host saw. OUT.maps: 40 bytes each. OUT.pics: what came out of the camera pins.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <map>
#include <string>
#include <vector>
#include "Vg1e_chip.h"
typedef uint64_t u64; typedef std::vector<uint8_t> bytes;
static bytes slurp(const std::string &p) { FILE *f = fopen(p.c_str(), "rb"); if (!f) { perror(p.c_str()); exit(2); } bytes v; uint8_t b[65536]; size_t n; while ((n = fread(b, 1, sizeof b, f)) > 0) v.insert(v.end(), b, b + n); fclose(f); return v; }
int main(int c, char **v) {
    Verilated::commandArgs(c, v); auto *t = new Vg1e_chip; bytes net = slurp(v[1]), pic = slurp(v[3]); u64 lock = strtoull(v[2], 0, 16); std::string out = v[4];
    std::map<std::string, std::string> o; for (int i = 5; i < c; i++) if (char *e = strchr(v[i], '=')) if (v[i][0] != '+') o[std::string(v[i], e)] = e + 1;
    auto num = [&](const char *k, int d) { return o.count(k) ? atoi(o[k].c_str()) : d; };
    const int W = 640, H = 480, n = num("n", 1), photo = num("photo", 1), LINES = num("lines", 500), LINE = num("line", 800), every = lock >> 48 & 15; const std::string lm = o.count("lamp") ? o["lamp"] : "ok";
    FILE *log = fopen((out + ".log").c_str(), "w"), *fm = fopen((out + ".maps").c_str(), "wb"), *fp = fopen((out + ".pics").c_str(), "wb");
    u64 cyc = 0; bool cam_on = false; int first = -1, frame = -1; u64 cc = 0; const uint8_t *cur = pic.data(); size_t pics = pic.size() / (W * H);
    u64 lit = 0, lamp_clocks = 0, no_lamp = 0; bool odd = false, pp = false, pv = false; bytes shot; int inline_ = 0, bad_lines = 0; bool ph_ = false;
    // I2C slave: notes the bytes of each transfer
    bool scl0 = true, sda0 = true, drive = false; int bits = -1; uint8_t sh = 0; std::vector<bytes> i2c;
    auto tick = [&] {
        // camera: pclk low three clocks, high three; data change as it falls
        if (cam_on) {
            int s = cc % 6, px = cc / 6 % LINE, ln = cc / 6 / LINE; if (cc == 0) { frame++; size_t k = first < 0 || frame < first ? 0 : (frame - first) / every; cur = &pic[(k < pics ? k : pics - 1) * W * H]; }
            if (s == 0) { int y = ln - 12, w = num("short", 0) && y == 100 ? W - 1 : W, h = num("cut", 0) ? 300 : H; bool de = y >= 0 && y < h && px >= 20 && px < 20 + w; t->cam_href = de; t->cam_d = de ? cur[y * W + px - 20] : 0x5A; t->cam_vsync = ln >= 2 && ln < 12 + h + 2; }
            t->cam_pclk = s >= 3; if (++cc == (u64)6 * LINE * LINES) cc = 0;
        }
        lit = t->lamp ? lit + 1 : 0; lamp_clocks += t->lamp;
        t->lamp_sense = lm == "tied" ? 1 : lm == "dead" ? 0 : lm == "dies" ? lit > 500 && lit < 1000000 : lit > 500;
        bool scl = !t->cam_scl_low, sda = !t->cam_sda_low && !(drive && !num("deaf", 0)); t->cam_sda = sda;
        if (scl && scl0 && sda0 && !sda) { bits = 0; i2c.push_back({}); } else if (scl && scl0 && !sda0 && sda) { bits = -1; if (i2c.size() && i2c.back() == bytes{0x48, 0x01, 0x00, 0x01}) cam_on = true; }
        else if (bits >= 0 && scl && !scl0) { if (bits < 8) sh = sh << 1 | sda; bits++; }
        else if (bits >= 0 && !scl && scl0) { if (bits == 8) { i2c.back().push_back(sh); drive = true; } if (bits == 9) { drive = false; bits = 0; } }
        scl0 = scl; sda0 = !t->cam_sda_low && !(drive && !num("deaf", 0));
        t->clk = 1; t->eval(); t->clk = 0; t->eval(); cyc++;
        // the processor's camera port
        if (t->pic_vsync && !pv) { shot.clear(); inline_ = bad_lines = 0; }
        if (t->pic_pclk && !pp && t->pic_vsync && t->pic_href) { shot.push_back(t->pic_d); inline_++; }
        if (!t->pic_href && ph_) { if (inline_ != W) bad_lines++; inline_ = 0; }
        if (!t->pic_vsync && pv) { fprintf(log, "picture %zu bytes, %d lines of a wrong length\n", shot.size(), bad_lines); uint32_t z = shot.size(); fwrite(&z, 4, 1, fp); fwrite(shot.data(), 1, z, fp); }
        if (t->pic_href && !t->lamp) no_lamp++; if (!t->pic_href && t->pic_d != 0x80) odd = true;
        pp = t->pic_pclk; pv = t->pic_vsync; ph_ = t->pic_href;
    };
    auto run = [&](u64 k) { while (k--) tick(); };
    auto byte = [&](uint8_t b, int half) { uint8_t r = 0; for (int i = 7; i >= 0; i--) { t->spi_mosi = b >> i & 1; run(half); t->spi_sck = 1; r = r << 1 | t->spi_miso; run(half); t->spi_sck = 0; } return r; };
    auto sel = [&](bool on) { t->spi_cs_n = !on; run(8); };
    auto wr = [&](int r, uint32_t d) { sel(1); byte(0x80 | r, 4); for (int i = 0; i < 4; i++) byte(d >> 8 * i, 4); run(4); sel(0); };
    auto rd = [&](int r, int k) { sel(1); byte(r, 6); byte(0, 6); std::vector<uint32_t> a(k); for (auto &w : a) for (int i = 0; i < 4; i++) w |= (uint32_t)byte(0, 6) << 8 * i; run(4); sel(0); return a; };
    auto words = [&](const char *s, const std::vector<uint32_t> &a) { fprintf(log, "%s", s); for (auto w : a) fprintf(log, " %08x", w); fputs("\n", log); };
    t->spi_cs_n = 1; t->cam_vsync = 0; t->allow_switch = 0; t->reset_n = 0; run(20); t->reset_n = 1; run(num("reset", 2000)); odd = false;
    words("id", rd(7, 1));
    u64 c0 = cyc; sel(1); byte(0x82, 4); for (auto b : net) byte(b, 4); run(4); sel(0); wr(2, lock >> 32); wr(4, lock); fprintf(log, "loaded in %llu clocks\n", (unsigned long long)(cyc - c0));
    sel(1); byte(0x82, 4); for (int i = 0; i < 16; i++) byte(0xEE, 4); run(4); sel(0); wr(4, 0xFFFFFFFF);          // must have no effect
    uint32_t s = 0; for (int i = 0; i < 200 && !((s = rd(1, 1)[0]) & 0x70); i++) run(10000);
    fprintf(log, "status %08x\n", s); for (auto &x : i2c) { fprintf(log, "i2c"); for (auto b : x) fprintf(log, " %02x", b); fputs("\n", log); }
    if (!(s & 16)) cam_on = true;                                      // a camera that sends all the same
    while (frame < 0) tick(); run(6 * LINE * 20);
    wr(1, 0x8F); wr(0, 1 | (photo ? 2 : 0) | (photo > 1 ? 4 : 0)); first = frame + 1; t->allow_switch = photo == 3;
    words("count", rd(6, 1)); fprintf(log, "first %d\n", first);
    int maps = 0, photos = 0; int after = lock >> 52 & 15;
    while (true) {
        int f = frame; while (frame == f) tick(); run(6 * LINE * 4);                      // just inside a new camera picture, before its first line
        int q = frame - first; if (q >= after && (q - after) % every == 0 && maps < n) { bool i = t->irq; auto m = rd(32, 10); uint32_t st = rd(1, 1)[0]; int k = 0; for (auto w : m) k += __builtin_popcount(w); fwrite(m.data(), 4, 10, fm); maps++; fprintf(log, "map %d cells, irq %d status %08x\n", k, i, st); wr(1, 1); }
        if (q >= 0) t->allow_switch = 0;
        while (cc < (u64)6 * LINE * (12 + H + 3) && cc) tick();                                // after its last line
        s = rd(1, 1)[0];
        if (photo && q >= 0) { photos++; fprintf(log, "photo after %d: status %08x irq %d\n", q, s, t->irq); words("hash", rd(16, 8)); words("statement", rd(64, 32)); wr(1, 6); }
        if (maps >= n || (!(s & 16) && q >= 2)) break;
        if (photo) { wr(0, 1 | 2 | (photo > 1 ? 4 : 0)); t->allow_switch = photo == 3; }
    }
    run(1000); fprintf(log, "lamp burnt %llu of %llu clocks, picture lines without lamp %llu, pins not at rest %d\n", (unsigned long long)lamp_clocks, (unsigned long long)cyc, (unsigned long long)no_lamp, odd);
    fclose(log); fclose(fm); fclose(fp); return 0;
}
