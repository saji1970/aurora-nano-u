// BOOM sleeps while the eye looks. It wakes when a person is seen, asks for a photo and checks it.
#include "plat.h"
#define EYE ((volatile uint32_t *)0x43050000)
extern const uint32_t net[], net_end[]; extern const uint32_t cfg; extern const uint8_t want_map[40]; extern const uint16_t want_pic[];
static uint8_t photo[128 + 153600] __attribute__((aligned(64)));
#define MTIME (*(volatile uint64_t *)0x200BFF8)
#define CSR(x) ({ uint64_t v; asm volatile("csrr %0, " #x : "=r"(v)); v; })
static void put(const char *s) { while (*s) plat_putc(*s++); }
static void num(uint64_t v) { char b[24]; int i = 24; b[--i] = 0; do b[--i] = '0' + v % 10; while (v /= 10); put(b + i); }
static void say(const char *s, uint64_t v) { put(s); num(v); }
static uint32_t claim;
static void sleep(void) {                                        // until the eye calls; interrupts stay masked, so no handler is needed
    while (!(EYE[1] & 3)) asm volatile("wfi");
    claim = *(volatile uint32_t *)0x0C200004;
}
int bench_main(void) {
    int bad = 0; if (EYE[7] != 0x45594531) { put("no eye\n"); return 1; }
    for (int i = 1; i < 32; i++) *(volatile uint32_t *)(0x0C000000L + 4 * i) = 1;
    *(volatile uint32_t *)0x0C002000 = ~1u; *(volatile uint32_t *)0x0C200000 = 0; asm volatile("csrw mie, %0" :: "r"(1 << 11));
    uint64_t t0 = MTIME, c0 = CSR(mcycle);
    for (const uint32_t *p = net; p < net_end; p += 2) { EYE[2] = p[0]; EYE[3] = p[1]; }
    EYE[4] = cfg; uint64_t t1 = MTIME, c1 = CSR(mcycle);
    say("loading: ", c1 - c0); say(" clocks, timer ", t1 - t0); put("\n");
    uint64_t per = (c1 - c0) / (t1 - t0);                        // clocks per tick; the core did not sleep here
    EYE[5] = (uintptr_t)photo; EYE[1] = 0xA3; EYE[0] = 0x1101;
    uint64_t i0 = CSR(minstret); c0 = CSR(mcycle); t0 = MTIME;
    sleep();
    uint64_t i1 = CSR(minstret); c1 = CSR(mcycle); t1 = MTIME;
    say("woken at picture ", EYE[6]); say(": about ", (t1 - t0) * per); say(" clocks passed, core awake ", c1 - c0); say(", instructions ", i1 - i0); say(", interrupt ", claim); put("\n");
    int cells = 0; for (int i = 0; i < 10; i++) { uint32_t m = EYE[32 + i], w; memcpy(&w, want_map + 4 * i, 4); bad += m != w; for (; m; m &= m - 1) cells++; }
    say("cells with a person: ", cells); put(bad ? " WRONG\n" : ", as TensorFlow Lite says\n");
    EYE[1] = 0xA1; *(volatile uint32_t *)0x0C200004 = claim; EYE[0] = 0x1103;
    // the next picture is recorded; a new map comes at its start, too
    do { EYE[1] = 0xA1; if (claim) *(volatile uint32_t *)0x0C200004 = claim; sleep(); } while (!(EYE[1] & 2));
    const uint16_t *px = (const uint16_t *)(photo + 128); int grey = 0, other = 0;
    for (int i = 0; i < 76800; i++) { if (px[i] == want_pic[i]) continue; if (px[i] == 0x8410) grey++; else other++; }
    say("photo in RAM: ", grey); say(" pixels covered, ", other); put(other || !grey ? " WRONG\n" : " wrong; status "); num(EYE[1]); put("\n"); bad += other != 0 || !grey;
    put("hash"); for (int i = 0; i < 8; i++) { put(" "); num(EYE[16 + i]); } put("\n");
    put(bad ? "RESULT FAIL\n" : "RESULT PASS\n"); return bad;
}
