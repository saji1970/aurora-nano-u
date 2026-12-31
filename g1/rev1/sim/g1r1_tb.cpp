// Aurora G1 rev 1 simulation harness (Verilator): everything outside the chip.
//
//   g1r1sim [--load ADDR FILE]... [--emmc IMAGE | --emmc-blank KB] [--sd IMAGE] [--max-cycles N] [--strap N]
//           [--shot-after TEXT] [--send-after PROMPT LINE]... [--script PROMPT FILE] [--ppm PREFIX] [--no-modem] [--trace-modem] [--no-usb] [--trace-usb]
//
// * DRAM: 128 MB at 0x8000_0000: the two RAM chips of the glasses board at pin
//   level (g1r1_hyperram.h; --ram-delay 1 makes them answer 5 ns later; +ram_w_lo=N, _hi and
//   +ram_r_lo, _hi say which of the chip's delay settings work), or a
//   fast stand-in behind the 64-bit port (g1r1sim-fast).
// * Console: UART0 prints to stdout; --send-after types LINE the next time
//   PROMPT appears (one entry per prompt); --script does it for each line of FILE.
// * Built-in storage: an eMMC chip backed by IMAGE, see g1r1_emmc.h.
// * a --script line "!key N" presses the button on GPIO N (low for 30 ms) instead of typing.
// * --strap sets GPIO_IN; bits 1:0 choose the boot source: 0 built-in storage,
//   1 SD card, 2 DRAM (what --load put there).
// * SD card: an SDHC card in SPI mode backed by the file IMAGE; writes go back
//   to the file at the end.
// * 5G modem: answers the AT commands of 3GPP TS 27.007/27.005 that the OS uses.
//   It is a model: no radio. Its data link is on USB, see g1r1_usb_modem.h.
// * Camera: a 320 x 240 RGB565 DVP sensor showing a street scene with a moving
//   figure, pixel clock = clk / 4.
// * Projector: see g1r1_panel.h. On the same pins, when software
//   switches them over, a screen with parallel RGB.
//   With --ppm the picture shown when each --send-after line is about to be typed,
//   or --shot-after TEXT has appeared, is written to PREFIX<n>.ppm, and the last
//   one to PREFIXlast.ppm.
// The run ends when software writes the system controller (power off / result).
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <deque>
#include <string>
#include <vector>
#include "Vg1r1_sim_top.h"
#include "g1r1_jtag.h"
#include "g1r1_emmc.h"
#include "g1r1_hyperram.h"
#include "g1r1_panel.h"
#include "g1r1_usb_modem.h"
#include "svdpi.h"
#include "verilated.h"

// ------------------------------------------------------------------ DRAM
static const uint32_t DRAM_BASE = 0x80000000u, DRAM_SIZE = 128u << 20;
static std::vector<uint8_t> dram(DRAM_SIZE, 0);
static uint64_t bad_mem = 0;

extern "C" long long g1r1_mem_read(int a) {
    uint32_t off = ((uint32_t)a - DRAM_BASE) & ~7u;
    if (off >= DRAM_SIZE) { bad_mem++; return 0; }
    long long v; memcpy(&v, &dram[off], 8); return v;
}
extern "C" void g1r1_mem_write(int a, long long d, int be) {
    uint32_t off = ((uint32_t)a - DRAM_BASE) & ~7u;
    if (off >= DRAM_SIZE) { bad_mem++; return; }
    if ((be & 0xFF) == 0xFF) { memcpy(&dram[off], &d, 8); return; }
    for (int i = 0; i < 8; i++) if (be & (1 << i)) dram[off + i] = (uint8_t)((uint64_t)d >> (8 * i));
}
static void load_file(uint32_t addr, const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f || addr < DRAM_BASE || addr - DRAM_BASE >= DRAM_SIZE) { fprintf(stderr, "g1r1sim: cannot load %s\n", path); exit(2); }
    size_t n = fread(&dram[addr - DRAM_BASE], 1, DRAM_SIZE - (addr - DRAM_BASE), f);
    fclose(f);
    fprintf(stderr, "g1r1sim: loaded %s (%zu bytes) at 0x%08x\n", path, n, addr);
}

// ------------------------------------------------------------------ SD card, SPI mode
struct SdCard {
    std::vector<uint8_t> img;
    std::string path;
    bool dirty = false, sck_d = false;
    int  bits = 0; uint8_t in = 0, out = 0xFF;
    std::deque<uint8_t> tx;                 // bytes to send
    uint8_t cmd[6]; int ncmd = 0;
    bool idle = true, app = false;
    enum { CMD, RDMULTI, WRTOKEN, WRDATA } st = CMD;
    bool wr_multi = false; uint32_t lba = 0; std::vector<uint8_t> wr;
    uint64_t reads = 0, writes = 0;

    static uint16_t crc16(const uint8_t *p, size_t n) {
        uint16_t c = 0;
        for (size_t i = 0; i < n; i++) { c ^= (uint16_t)p[i] << 8; for (int b = 0; b < 8; b++) c = (c & 0x8000) ? (c << 1) ^ 0x1021 : c << 1; }
        return c;
    }
    void open(const char *p) {
        path = p; FILE *f = fopen(p, "rb");
        if (!f) { fprintf(stderr, "g1r1sim: cannot open %s\n", p); exit(2); }
        fseek(f, 0, SEEK_END); long n = ftell(f); rewind(f);
        size_t cap = ((size_t)n + (512u << 10) - 1) / (512u << 10) * (512u << 10);   // CSD v2 counts 512 KB units
        img.assign(cap, 0); if (fread(img.data(), 1, n, f) != (size_t)n) exit(2); fclose(f);
        fprintf(stderr, "g1r1sim: SD card %s, %zu KB\n", p, cap >> 10);
    }
    void save() { if (dirty) { FILE *f = fopen(path.c_str(), "wb"); if (f) { fwrite(img.data(), 1, img.size(), f); fclose(f); } } }
    void block(const uint8_t *p, size_t n) {
        tx.push_back(0xFF); tx.push_back(0xFE);
        for (size_t i = 0; i < n; i++) tx.push_back(p[i]);
        uint16_t c = crc16(p, n); tx.push_back(c >> 8); tx.push_back(c & 0xFF);
    }
    void sector(uint32_t a) {
        if ((uint64_t)a * 512 + 512 > img.size()) { tx.push_back(0x08); return; }   // out of range token
        block(&img[(size_t)a * 512], 512); reads++;
    }
    void command() {
        uint8_t c = cmd[0] & 0x3F; uint32_t arg = cmd[1] << 24 | cmd[2] << 16 | cmd[3] << 8 | cmd[4];
        bool a = app; app = false;
        uint8_t r1 = idle ? 1 : 0;
        if (c == 12) { tx.clear(); st = CMD; tx.push_back(0xFF); tx.push_back(0x00); tx.push_back(0xFF); return; }
        tx.push_back(0xFF);
        if (a && c == 41) { idle = false; tx.push_back(0); return; }
        if (a && c == 13) { tx.push_back(r1); tx.push_back(0); std::vector<uint8_t> z(64, 0); block(z.data(), 64); return; }
        if (a && c == 51) { tx.push_back(r1); uint8_t scr[8] = {0x02, 0x25, 0x80, 0, 0, 0, 0, 0}; block(scr, 8); return; }
        if (a && c == 23) { tx.push_back(r1); return; }
        switch (c) {
        case 0:  idle = true; st = CMD; tx.push_back(1); break;
        case 8:  tx.push_back(r1); tx.push_back(0); tx.push_back(0); tx.push_back(1); tx.push_back(cmd[4]); break;
        case 9: {
            uint32_t csz = (uint32_t)(img.size() / (512u << 10)) - 1;
            uint8_t csd[16] = {0x40, 0x0E, 0x00, 0x32, 0x5B, 0x59, 0x00, (uint8_t)(csz >> 16), (uint8_t)(csz >> 8), (uint8_t)csz,
                               0x7F, 0x80, 0x0A, 0x40, 0x00, 0x01};
            tx.push_back(r1); block(csd, 16); break; }
        case 10: { uint8_t cid[16] = {0x41, 'A', 'U', 'G', '1', 'S', 'D', 0, 0x10, 0, 0, 0, 1, 0x01, 0xAC, 1}; tx.push_back(r1); block(cid, 16); break; }
        case 13: tx.push_back(r1); tx.push_back(0); break;
        case 16: case 59: tx.push_back(r1); break;
        case 17: tx.push_back(r1); sector(arg); break;
        case 18: tx.push_back(r1); lba = arg; st = RDMULTI; break;
        case 24: case 25: tx.push_back(r1); lba = arg; wr_multi = (c == 25); st = WRTOKEN; break;
        case 55: app = true; tx.push_back(r1); break;
        case 58: tx.push_back(r1); tx.push_back(idle ? 0x40 : 0xC0); tx.push_back(0xFF); tx.push_back(0x80); tx.push_back(0); break;
        default: tx.push_back(r1 | 4);
        }
    }
    uint8_t byte(uint8_t b) {                // one byte in, the next byte out
        if (st == WRTOKEN) {
            if (b == 0xFE || (wr_multi && b == 0xFC)) { st = WRDATA; wr.clear(); }
            else if (wr_multi && b == 0xFD) { st = CMD; tx.push_back(0xFF); tx.push_back(0x00); }
        } else if (st == WRDATA) {
            wr.push_back(b);
            if (wr.size() == 514) {
                bool ok = (uint64_t)lba * 512 + 512 <= img.size();
                if (ok) { memcpy(&img[(size_t)lba * 512], wr.data(), 512); dirty = true; writes++; }
                lba++;
                tx.push_back(ok ? 0x05 : 0x0D); tx.push_back(0x00); tx.push_back(0x00);     // data response, busy
                st = wr_multi ? WRTOKEN : CMD;
            }
        } else if (ncmd || (b & 0xC0) == 0x40) {
            cmd[ncmd++] = b;
            if (ncmd == 6) { ncmd = 0; command(); }
        }
        if (tx.empty() && st == RDMULTI) sector(lba++);
        if (tx.empty()) return 0xFF;
        uint8_t o = tx.front(); tx.pop_front(); return o;
    }
    // called every clock; returns MISO
    int step(bool cs_n, bool sck, bool mosi) {
        if (img.empty()) return 1;
        if (cs_n) { bits = 0; ncmd = 0; sck_d = sck; out = 0xFF; if (st == RDMULTI) st = CMD; if (st == CMD) tx.clear(); return 1; }
        if (sck && !sck_d) { in = in << 1 | mosi; bits++; }
        if (!sck && sck_d) { out = out << 1 | 1; if (bits == 8) { bits = 0; out = byte(in); } }
        sck_d = sck;
        return out >> 7;
    }
};

// ------------------------------------------------------------------ 5G modem (AT command model)
struct Modem {
    bool on = true, trace = false, echo = true;
    std::string line, tx; bool sms_text = false; std::string sms_to; int sms_ref = 0; bool radio = false, data = false;
    uint64_t next = 0, reg_at = 0;
    void say(const std::string &s) { tx += "\r\n" + s + "\r\n"; }
    void at(uint64_t cyc) {
        std::string c = line; line.clear();
        for (auto &ch : c) ch = (char)toupper(ch);
        if (c.rfind("AT", 0) != 0) return;
        std::string a = c.substr(2);
        bool reg = radio && cyc >= reg_at;
        if (a == "" || a == "+CMEE=2" || a == "+CMGF=1") say("OK");
        else if (a == "E0") { echo = false; say("OK"); }
        else if (a == "I") { say("Aurora 5G modem model"); say("OK"); }
        else if (a == "+CPIN?") { say("+CPIN: READY"); say("OK"); }
        else if (a == "+CFUN=1") { if (!radio) { radio = true; reg_at = cyc + 300000; } say("OK"); }
        else if (a == "+CSQ") { say(reg ? "+CSQ: 24,99" : "+CSQ: 99,99"); say("OK"); }
        else if (a == "+C5GREG?") { say(reg ? "+C5GREG: 0,1" : "+C5GREG: 0,2"); say("OK"); }
        else if (a == "+COPS?") { say(reg ? "+COPS: 0,0,\"TEST NETWORK\",11" : "+COPS: 0"); say("OK"); }
        else if (a == "+CCLK?") { say(reg ? "+CCLK: \"26/12/24,18:30:00+22\"" : "+CCLK: \"70/01/01,00:00:00+00\""); say("OK"); }
        else if (a.rfind("+CGDCONT=1,\"IP\"", 0) == 0) say("OK");
        else if (a == "+CGACT=1,1" && reg) { data = true; say("OK"); }
        else if (a == "+CGACT=0,1") { data = false; say("OK"); }
        else if (a.rfind("+CMGS=", 0) == 0 && reg) { sms_to = a.substr(6); sms_text = true; tx += "\r\n> "; }
        else say("ERROR");
    }
    void in(uint8_t b, uint64_t cyc) {
        if (trace) fprintf(stderr, "[modem<%02x]", b);
        if (sms_text) {
            if (b == 0x1A) { sms_text = false; fprintf(stderr, "\n[modem model: SMS to %s: \"%s\"]\n", sms_to.c_str(), line.c_str()); line.clear();
                             say("+CMGS: " + std::to_string(++sms_ref)); say("OK"); }
            else if (b == 0x1B) { sms_text = false; line.clear(); say("OK"); }
            else line += (char)b;
            return;
        }
        if (echo) tx += (char)b;
        if (b == '\r') at(cyc); else if (b != '\n') line += (char)b;
    }
};

// ------------------------------------------------------------------ camera: 320 x 240 RGB565
struct Camera {
    static const int W = 320, H = 240, HB = 80, VB = 24;       // blanking in bytes / lines
    std::vector<uint8_t> img, photos; int x = 0, y = H, frame = 0, div = 0, still = 99; bool xclk = false;
    size_t shown = 0;                                          // photo in front of the camera
    void open(const char *p) {                                 // photos of W x H RGB565, one after another
        FILE *f = fopen(p, "rb"); int c;
        if (!f) { fprintf(stderr, "g1r1sim: cannot open %s\n", p); exit(2); }
        while ((c = fgetc(f)) != EOF) photos.push_back((uint8_t)c);
        fclose(f);
        if (photos.empty() || photos.size() % (W * H * 2)) { fprintf(stderr, "g1r1sim: %s: not %dx%d RGB565 photos\n", p, W, H); exit(2); }
    }
    static uint16_t rgb(int r, int g, int b) { return (uint16_t)((r >> 3) << 11 | (g >> 2) << 5 | (b >> 3)); }
    void render() {
        img.resize(W * H * 2);
        if (!photos.empty()) {
            size_t n = std::min(shown, photos.size() / img.size() - 1);
            memcpy(img.data(), &photos[n * img.size()], img.size());
            return;
        }
        int px = 60 + (frame * 24) % 180;                      // the walking figure
        for (int j = 0; j < H; j++) for (int i = 0; i < W; i++) {
            int r, g, b;
            if (j < 110) { r = 120 + j / 2; g = 160 + j / 2; b = 215; }                          // sky
            else { int s = (j - 110) / 2; r = g = b = 70 + s / 2; if (abs(i - 160) < 2 + (j - 110) / 20 && (j / 12) & 1) r = g = b = 220; }   // road
            if (i < 70 && j > 40 && j < 150)  { r = 150; g = 105; b = 85; if ((i / 10) % 2 && (j / 14) % 2) { r = 240; g = 215; b = 120; } }  // house
            if (i > 245 && j > 60 && j < 150) { r = 95; g = 110; b = 130; if ((i / 9) % 2 && (j / 11) % 2) { r = 60; g = 75; b = 95; } }
            int dx = i - px, dy = j - 105;
            if (dx * dx + dy * dy < 81) { r = 225; g = 180; b = 150; }                           // head
            if (abs(dx) < 11 && j >= 114 && j < 155) { r = 200; g = 50; b = 45; }                // coat
            if (j >= 155 && j < 192 && (abs(dx - 5) < 4 || abs(dx + 5) < 4)) { r = 35; g = 40; b = 70; }
            uint16_t p = rgb(r, g, b);
            img[2 * (j * W + i)] = p & 0xFF; img[2 * (j * W + i) + 1] = p >> 8;
        }
    }
    template <class T> void step(T *t) {                       // pclk = clk / 4, half of the clock the chip gives
        if (t->cam_xclk != xclk) { xclk = t->cam_xclk; still = 0; } else if (++still > 4) { still = 99; t->cam_pclk = 0; return; }
        if (++div < 4) { t->cam_pclk = div >= 2; return; }
        div = 0; t->cam_pclk = 0;
        if (++x == 2 * W + HB) { x = 0; if (++y == H + VB) { y = 0; } if (y == H) frame++; if (y == H + VB - 1) render(); }
        bool de = y < H && x < 2 * W && !img.empty();
        t->cam_vsync = y >= H && y < H + VB - 2;
        t->cam_href = de; t->cam_data = de ? img[y * 2 * W + x] : 0;
    }
};

// ------------------------------------------------------------------ screen
struct Screen {
    std::vector<uint8_t> cur, last; int w = 0, x = 0, h = 0, lw = 0, lh = 0; bool vs = false; uint64_t frames = 0;
    bool ck = false; uint64_t first = 0, last_at = 0;
    void step(bool on, bool c, bool de, uint32_t d, uint64_t now) {      // the pins; pixels are taken when the clock rises
        if (on && c && !ck) { uint64_t f = frames; pixel(de, d >> 17 & 1, (d >> 11 & 31) * 0x21 / 4 << 16 | (d >> 5 & 63) * 0x41 / 16 << 8 | (d & 31) * 0x21 / 4); if (f != frames) { last_at = now; if (f == 0) first = now; } }
        ck = on && c;
    }
    void pixel(bool de, bool vsync, uint32_t rgb) {
        if (de) { cur.push_back(rgb >> 16); cur.push_back(rgb >> 8); cur.push_back(rgb); x++; }
        else if (x) { w = x; x = 0; h++; }
        if (vsync && !vs && h) { last.swap(cur); lw = w; lh = h; cur.clear(); h = 0; frames++; }
        vs = vsync;
    }
    void save(const std::string &p) {
        if (last.empty()) return;
        FILE *f = fopen(p.c_str(), "wb"); if (!f) return;
        fprintf(f, "P6\n%d %d\n255\n", lw, lh); fwrite(last.data(), 1, last.size(), f); fclose(f);
        fprintf(stderr, "\ng1r1sim: screen %dx%d -> %s\n", lw, lh, p.c_str());
    }
};

#ifdef FAST_RAM
static const bool HYPER = false;
#else
static const bool HYPER = true;
#endif

// A device on the board's I2C bus (GPIO23 clock, GPIO24 data): only the identity register of the motion
// sensor LSM6DSV16X, address 0x6A, register 0x0F = 0x70. Everything else reads 0.
struct I2cSensor {
    bool scl = true, sda = true, low = false, on = false, read = false; int bit = 0, byte = 0; uint8_t in = 0, reg = 0, out = 0; unsigned done = 0;
    void step(bool c, bool d) {                 // the lines as they are, our own pull included
        if (c && scl && sda && !d) { on = true; bit = byte = 0; low = false; read = false; }        // start
        else if (c && scl && !sda && d) { on = low = false; }                                       // stop
        else if (on && c && !scl) { if (bit < 8) in = in << 1 | d; else if (read && byte && d) on = false; bit++; }
        else if (on && !c && scl) {
            if (bit == 8) {                     // the acknowledge bit comes next
                if (!byte) { low = in >> 1 == 0x6A; if (!low) on = false; read = in & 1; }
                else if (!read) { low = true; if (byte == 1) reg = in; }
                else { low = false; done++; }
            } else {
                if (bit == 9) { bit = 0; byte++; out = reg == 0x0F ? 0x70 : 0; }
                low = read && byte && !(out >> (7 - bit) & 1);
            }
        }
        scl = c; sda = d;
    }
};

// A stand-in for a fingerprint reader, SPI mode 0. First byte: register, bit 7 = write; then data.
// 0 identity 0xA5, 1 command (1 = take a picture; ready 0.2 ms later, seen on the interrupt line, GPIO28),
// 2 the picture, 64 x 64 bytes one after the other. No real reader works like this in detail.
struct Scanner {
    bool sck = false, cs = true, irq = false; int bits = 0, n = 0; uint8_t in = 0, out = 0, reg = 0, miso = 1; unsigned at = 0; uint64_t ready = 0, pictures = 0, errors = 0;
    static uint8_t pixel(unsigned i) { unsigned x = i % 64, y = i / 64; return (uint8_t)((x * x + y * y) / 8); }
    void step(bool c, bool k, bool d, uint64_t now) {
        if (ready && now >= ready) { ready = 0; irq = true; at = 0; pictures++; }
        if (c != cs) { if (k) errors++; if (c && bits) errors++; bits = n = 0; out = 0; miso = 1; }
        else if (!c && k && !sck) {
            in = in << 1 | d;
            if (++bits == 8) {
                bits = 0;
                if (!n) reg = in; else if (reg == 0x81 && in == 1) { irq = false; ready = now + 10000; }
                n++; out = reg == 0 ? 0xA5 : reg == 2 && irq ? pixel(at++ & 4095) : 0;
            }
        } else if (!c && !k && sck) { miso = out >> 7; out <<= 1; }
        cs = c; sck = k;
    }
};

int main(int argc, char **argv) {
    Verilated::commandArgs(argc, argv);
    const uint32_t UP = 0x01E000FC;             // pull-ups on the board: six buttons, two I2C buses
    uint64_t max_cycles = 20000000000ull;
    std::deque<std::pair<std::string, std::string>> sends;
    std::string ppm; uint32_t strap = 0; bool reset_pin = true;
    SdCard sd; Emmc emmc; Modem modem; Camera cam; Screen scr; UsbModem usb; HyperRam ram(dram); Panel panel; Jtag jtag; I2cSensor sensor; Scanner scanner; uint32_t press = 0; uint64_t press_until = 0;
    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        auto need = [&](int n) { if (i + n >= argc) { fprintf(stderr, "g1r1sim: %s needs %d argument(s)\n", a.c_str(), n); exit(2); } };
        if (a == "--load") { need(2); load_file((uint32_t)strtoul(argv[i + 1], nullptr, 0), argv[i + 2]); i += 2; }
        else if (a == "--sd") { need(1); sd.open(argv[++i]); }
        else if (a == "--emmc") { need(1); emmc.open(argv[++i]); }
        else if (a == "--emmc-blank") { need(1); emmc.blank(strtoul(argv[++i], nullptr, 0)); }
        else if (a == "--trace-emmc") emmc.trace = true;
        else if (a == "--max-cycles") { need(1); max_cycles = strtoull(argv[++i], nullptr, 0); }
        else if (a == "--strap") { need(1); strap = (uint32_t)strtoul(argv[++i], nullptr, 0); }
        else if (a == "--send-after") { need(2); sends.push_back({argv[i + 1], std::string(argv[i + 2]) + "\n"}); i += 2; }
        else if (a == "--shot-after") { need(1); sends.push_back({argv[++i], ""}); }
        else if (a == "--script") {
            need(2); FILE *f = fopen(argv[i + 2], "r"); char l[256];
            if (!f) { fprintf(stderr, "g1r1sim: cannot open %s\n", argv[i + 2]); return 2; }
            while (fgets(l, sizeof l, f)) sends.push_back({argv[i + 1], l});
            fclose(f); i += 2;
        }
        else if (a == "--ppm") { need(1); ppm = argv[++i]; }
        else if (a == "--camera") { need(1); cam.open(argv[++i]); }        // the next photo with every line of the script
        else if (a == "--no-modem") modem.on = false;
        else if (a == "--trace-modem") modem.trace = true;
        else if (a == "--ram-delay") { need(1); ram.delay = atoi(argv[++i]); }
        else if (a == "--no-reset") reset_pin = false;
        else if (a == "--no-usb") usb.on = false;
        else if (a == "--jtag") { need(1); jtag.listen_on(atoi(argv[++i])); }
        else if (a == "--trace-usb") usb.trace = true;
        else if (a[0] == '+') continue;            // for the Verilog side ($value$plusargs)
        else { fprintf(stderr, "g1r1sim: unknown option %s\n", a.c_str()); return 2; }
    }

    auto *top = new Vg1r1_sim_top;
    top->clk = 0; top->rst_n = !reset_pin; top->uart_rx_valid = 0; top->modem_rx_valid = 0; top->sd_miso = 1; top->spi_miso = 1;
    top->cam_vsync = 1; top->cam_href = 0; top->cam_pclk = 0; top->gpio_in = strap | UP;
    top->emmc_cmd_i = 1; top->emmc_dat_i = 0xFF; top->disp_d_i = 0;
    top->jtag_tck = 0; top->jtag_tms = 1; top->jtag_tdi = 1; top->jtag_trst_n = 0; top->modem_cts_n = 0;
    top->usb_clk = 0; top->usb_dp_i = usb.dp(); top->usb_dm_i = usb.dm();
    top->ram_phase = 0; top->ram_dq_i = 0; top->ram_rwds_i = 0;
    for (int i = 0; i < 20; i++) { top->clk = !top->clk; top->eval(); }
    top->rst_n = 1;

    std::string tail, typing; uint64_t next_type = 0, cyc = 0; int rc = 3, shots = 0, lines = 0; uint64_t shot_at = 0;      // shot_at: clock
    auto ram_step = [&] {                    // once per quarter clock
        ram.step(top->ram_rst_n, top->ram_cs_n, top->ram_ck, top->ram_dq_oe, top->ram_dq_o, top->ram_rwds_oe, top->ram_rwds_o);
        top->ram_dq_i = ram.dq_i; top->ram_rwds_i = ram.rwds_i;
    };
    auto quarter = [&](int level) { if (HYPER) { ram_step(); top->ram_phase = level; top->eval(); ram_step(); } };
    auto t0 = std::chrono::steady_clock::now();
    for (cyc = 0; cyc < max_cycles; cyc++) {
        // inputs settle while the clock is low, then the rising edge
        // one 48 MHz clock for chip and USB; the USB edge comes half a clock later
        const bool usb_edge = true;
        top->clk = 0; top->usb_clk = usb_edge; top->eval();
        if (usb_edge) { usb.step(top->usb_oe, top->usb_dp_o, top->usb_dm_o); top->usb_dp_i = usb.dp(); top->usb_dm_i = usb.dm(); }
        quarter(0);
        top->clk = 1; top->usb_clk = 0; top->eval();
        quarter(1);
        if (usb.on && cyc % 5000 == 0) { usb.link(modem.data); usb.network(cyc * 125 / 6); }

        if (top->uart_tx_valid) {
            char ch = (char)top->uart_tx_data;
            fputc(ch, stdout); if (ch == '\n' || ch == ' ') fflush(stdout);
            tail.push_back(ch); if (tail.size() > 256) tail.erase(0, 128);
            if (!sends.empty() && typing.empty() && !shot_at) {
                const std::string &p = sends.front().first;
                if (tail.size() >= p.size() && tail.compare(tail.size() - p.size(), p.size(), p) == 0) {
                    if (lines && !sends.front().second.empty()) cam.shown++;
                    lines += !sends.front().second.empty();
                    typing = sends.front().second; sends.pop_front(); tail.clear(); next_type = cyc + 100000;
                    // the screen first, 40 ms later: time enough for two whole pictures
                    if (!ppm.empty() && (panel.frames || scr.frames)) { shot_at = cyc + 2000000; next_type = UINT64_MAX; }
                }
            }
        }
        if (typing.compare(0, 5, "!key ") == 0 && cyc >= next_type) {      // a script line "!key N": GPIO N low for 30 ms
            press = 1u << atoi(typing.c_str() + 5); press_until = cyc + 1500000; typing.clear();
        }
        if (press && cyc >= press_until) press = 0;
        top->uart_rx_valid = 0;
        if (!typing.empty() && cyc >= next_type) {
            top->uart_rx_valid = 1; top->uart_rx_data = (uint8_t)typing[0]; typing.erase(0, 1); next_type = cyc + 20000;
        }
        // modem at 115200 baud: about 4167 clocks per character
        if (modem.on && top->modem_tx_valid) modem.in(top->modem_tx_data, cyc);
        top->modem_rx_valid = 0;
        if (!modem.tx.empty() && cyc >= modem.next) {
            top->modem_rx_valid = 1; top->modem_rx_data = (uint8_t)modem.tx[0]; modem.tx.erase(0, 1); modem.next = cyc + 4167;
        }
        top->sd_miso = sd.step(top->sd_cs_n, top->sd_sck, top->sd_mosi);
        scanner.step(top->spi_cs_n, top->spi_sck, top->spi_mosi, cyc); top->spi_miso = scanner.miso;
        emmc.step(top->emmc_clk, top->emmc_rst_n, top->emmc_cmd_oe, top->emmc_cmd_o, top->emmc_dat_oe, top->emmc_dat_o);
        top->emmc_cmd_i = emmc.cmd_i; top->emmc_dat_i = emmc.dat_i;
        // spare pins wired on the simulated board: GPIO30 holds back the modem port's sending, GPIO29 sees its RTS
        top->modem_cts_n = top->gpio_oe >> 30 & top->gpio_out >> 30 & 1;
        uint32_t pins = ((strap | UP) & ~(1u << 29) & ~press) | (uint32_t)top->modem_rts_n << 29 | (uint32_t)scanner.irq << 28;
        uint32_t bus = (pins & ~top->gpio_oe) | (top->gpio_out & top->gpio_oe);
        if (sensor.low) bus &= ~(1u << 24);
        sensor.step(bus >> 23 & 1, bus >> 24 & 1);
        top->gpio_in = sensor.low ? pins & ~(1u << 24) : pins;
        jtag.step(top->jtag_tdo);
        top->jtag_tck = jtag.tck; top->jtag_tms = jtag.tms; top->jtag_tdi = jtag.tdi; top->jtag_trst_n = jtag.trst_n;
        cam.step(top);
        const bool rgb = top->disp_d_oe >> 17 & 1;          // the pins carry parallel RGB
        scr.step(rgb, top->disp_sck, top->disp_cs_n, top->disp_d_o, cyc);
        if (!rgb) panel.step(top->disp_cs_n, top->disp_sck, top->disp_d_o, top->disp_d_oe); top->disp_d_i = panel.d_i;
        if (shot_at && cyc >= shot_at) {
            shot_at = 0; next_type = cyc;
            std::string name = ppm + std::to_string(shots++) + ".ppm";
            if (scr.frames) scr.save(name); else panel.save(name);
        }
        if (top->poweroff) {
            uint16_t code = top->sys_code; rc = (code == 0x5555 || code == 0x3333) ? 0 : 1;
            fflush(stdout);
            fprintf(stderr, "\ng1r1sim: syscon code 0x%04x -> %s\n", code, rc ? "FAIL" : "PASS / power off");
            break;
        }
    }
    double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count();
    if (cyc >= max_cycles) fprintf(stderr, "\ng1r1sim: stopped at max cycles\n");
    if (!ppm.empty()) { scr.save(ppm + "rgb-last.ppm"); if (panel.frames) panel.save(ppm + "last.ppm"); }
    fprintf(stderr, "g1r1sim: projector %llu pictures, %llu errors\n", (unsigned long long)panel.frames, (unsigned long long)panel.errors);
    if (panel.errors || scanner.errors) { rc = 1; if (scanner.errors) fprintf(stderr, "g1r1sim: scanner: SCK wrong at select\n"); }
    sd.save(); emmc.save();
    fprintf(stderr, "g1r1sim: %llu cycles, %.1f s, %.0f kcycles/s; %llu frames shown, %d camera frames, SD %llu reads %llu writes, %llu bad DRAM accesses\n",
            (unsigned long long)cyc, secs, cyc / secs / 1e3, (unsigned long long)scr.frames, cam.frame,
            (unsigned long long)sd.reads, (unsigned long long)sd.writes, (unsigned long long)bad_mem);
    if (HYPER) {
        if (ram.setups) fprintf(stderr, "g1r1sim: RAM set up %llu times, %llu rules broken while trying out delays\n", (unsigned long long)ram.setups, (unsigned long long)ram.trying);
        fputs(ram.log.c_str(), stderr);
        fprintf(stderr, "g1r1sim: RAM %llu bursts, %.1f bytes each, longest %llu ns, %llu rules broken\n", (unsigned long long)ram.bursts,
                ram.bursts ? (double)ram.bytes / ram.bursts : 0.0, (unsigned long long)ram.longest * 5, (unsigned long long)ram.errors);
        if (ram.errors) rc = 1;
    }
    if (!emmc.img.empty()) fprintf(stderr, "g1r1sim: eMMC %llu blocks read, %llu written, %llu CRC errors\n",
            (unsigned long long)emmc.reads, (unsigned long long)emmc.writes, (unsigned long long)emmc.crc_errors);
    if (usb.on) fprintf(stderr, "g1r1sim: USB modem: %llu frames from the chip, %llu to the chip, %llu CRC errors; %llu bytes from the chip, %llu packets sent twice\n",
            (unsigned long long)usb.rx_frames, (unsigned long long)usb.tx_frames, (unsigned long long)usb.crc_errors, (unsigned long long)usb.rx_bytes, (unsigned long long)usb.repeats);
    top->final(); delete top;
    return rc;
}
