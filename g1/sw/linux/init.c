// /init for the Aurora G1 revision-0 Linux image.
//
// A tiny user-space program with no C library: it mounts /proc, prints the
// system, and gives a small shell ("g1> ") whose "npu" command runs a
// matrix-vector product on the Aurora-Nano NPU straight from user space and
// checks it against the CPU. It is linked as a bFLT executable (the format
// no-MMU Linux loads) by flatten.py.
#include <stdint.h>

typedef long sl;
static sl sys(sl n, sl a, sl b, sl c, sl d, sl e) {
    register sl a0 __asm__("a0") = a, a1 __asm__("a1") = b, a2 __asm__("a2") = c,
                a3 __asm__("a3") = d, a4 __asm__("a4") = e, a7 __asm__("a7") = n;
    __asm__ volatile("ecall" : "+r"(a0) : "r"(a1), "r"(a2), "r"(a3), "r"(a4), "r"(a7) : "memory");
    return a0;
}
#define SYS_openat 56
#define SYS_close 57
#define SYS_read 63
#define SYS_write 64
#define SYS_exit 93
#define SYS_reboot 142
#define SYS_mount 40
#define SYS_mkdirat 34
#define SYS_clock_nanosleep_time64 407
#define AT_FDCWD (-100)

static int slen(const char *s) { int n = 0; while (s[n]) n++; return n; }
static void out(const char *s) { sys(SYS_write, 1, (sl)s, slen(s), 0, 0); }
static void outdec(int32_t v) {
    char b[12]; int n = 0; uint32_t u = v < 0 ? -(uint32_t)v : (uint32_t)v;
    if (v < 0) out("-");
    do { b[n++] = '0' + u % 10; u /= 10; } while (u);
    char r[12]; int k = 0; while (n) r[k++] = b[--n]; r[k] = 0; out(r);
}
static int streq(const char *a, const char *b) { while (*a && *a == *b) { a++; b++; } return *a == *b; }

static void cat(const char *path, int max_lines) {
    int fd = (int)sys(SYS_openat, AT_FDCWD, (sl)path, 0, 0, 0);
    if (fd < 0) { out("  (cannot open "); out(path); out(")\n"); return; }
    char buf[256]; int lines = 0; sl n;
    while (lines < max_lines && (n = sys(SYS_read, fd, (sl)buf, sizeof buf, 0, 0)) > 0) {
        int end = 0;
        while (end < n && lines < max_lines) { if (buf[end++] == '\n') lines++; }
        sys(SYS_write, 1, (sl)buf, end, 0, 0);
    }
    sys(SYS_close, fd, 0, 0, 0, 0);
}

static inline uint32_t rdcycle(void) { uint32_t v; __asm__ volatile("rdcycle %0" : "=r"(v)); return v; }

#define NPU 0x40000000u
#define R32(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define R8(a)  (*(volatile uint8_t  *)(uintptr_t)(a))

static void npu_demo(void) {
    enum { R = 32, C = 32 };
    static int8_t W[R][C], x[C];
    if (R8(NPU + 0xF0F) != 0xA5) { out("  NPU not found\n"); return; }
    for (int r = 0; r < R; r++) for (int c = 0; c < C; c++) W[r][c] = (int8_t)((r * 11 + c * 7) % 37 - 18);
    for (int c = 0; c < C; c++) x[c] = (int8_t)((c * 9) % 25 - 12);
    for (int r = 0; r < R; r++)
        for (int c = 0; c < C; c += 4)
            R32(NPU + r * C + c) = (uint8_t)W[r][c] | (uint8_t)W[r][c + 1] << 8 |
                                   (uint32_t)(uint8_t)W[r][c + 2] << 16 | (uint32_t)(uint8_t)W[r][c + 3] << 24;
    for (int c = 0; c < C; c += 4)
        R32(NPU + 0x800 + c) = (uint8_t)x[c] | (uint8_t)x[c + 1] << 8 |
                               (uint32_t)(uint8_t)x[c + 2] << 16 | (uint32_t)(uint8_t)x[c + 3] << 24;
    R8(NPU + 0xF05) = 0;
    uint32_t t0 = rdcycle();
    R32(NPU + 0xF00) = (0u << 24) | ((C / 8) << 16) | (R << 8) | 1;
    while (R8(NPU + 0xF04) & 1) ;
    uint32_t t1 = rdcycle();
    int32_t ref[R];
    for (int r = 0; r < R; r++) { int32_t a = 0; for (int c = 0; c < C; c++) a += W[r][c] * x[c]; ref[r] = a; }
    uint32_t t2 = rdcycle();
    int bad = 0;
    for (int r = 0; r < R; r++) if ((int32_t)R32(NPU + 0xD00 + 4 * r) != ref[r]) bad++;
    out("  NPU: y = W x, 32x32 INT8, from Linux user space\n");
    out("  y[0..3] = "); for (int r = 0; r < 4; r++) { outdec((int32_t)R32(NPU + 0xD00 + 4 * r)); out(" "); }
    out("\n  NPU "); outdec((int32_t)(t1 - t0)); out(" cycles, CPU "); outdec((int32_t)(t2 - t1));
    out(" cycles, "); outdec(bad); out(" mismatches\n");
}

#define AUD 0x10200000u
static void mic_demo(void) {
    if (R32(AUD + 0x18) != 0x30445541u) { out("  audio block not found\n"); return; }
    R32(AUD + 0x14) = 1;                      // PDM clock divider
    R32(AUD + 0x00) = 2;                      // RX on
    while (((R32(AUD + 0x04) >> 16) & 0x3F) < 24) ;
    int32_t sum = 0;
    for (int i = 0; i < 24; i++) { int32_t v = (int32_t)R32(AUD + 0x0C); if (i >= 16) sum += v; }
    R32(AUD + 0x00) = 0;
    out("  PDM microphone, 4th-order CIC / 64, level = "); outdec(sum / 8); out(" (of 32767)\n");
    // play one stereo frame to the codec over I2S
    R32(AUD + 0x10) = 2; R32(AUD + 0x08) = 0x40004000u; R32(AUD + 0x00) = 1;
    while (R32(AUD + 0x04) & 0x3F) ;
    out("  I2S: frame sent to the speaker codec\n");
    R32(AUD + 0x00) = 0;
}

static void info(void) {
    out("--- /proc/cpuinfo\n"); cat("/proc/cpuinfo", 12);
    out("--- /proc/meminfo\n"); cat("/proc/meminfo", 3);
    out("--- /proc/uptime\n");  cat("/proc/uptime", 1);
    out("--- /proc/version\n"); cat("/proc/version", 1);
}

// The console is in canonical mode: the tty echoes and hands over whole lines.
static int readline(char *b, int n) {
    int k = 0;
    while (k < n - 1) {
        char ch; sl r = sys(SYS_read, 0, (sl)&ch, 1, 0, 0);
        if (r <= 0) continue;
        if (ch == '\r' || ch == '\n') break;
        b[k++] = ch;
    }
    b[k] = 0;
    return k;
}

static void sleep_ms(int ms) {
    int64_t ts[2] = { 0, (int64_t)ms * 1000000 };          // struct __kernel_timespec
    sys(SYS_clock_nanosleep_time64, 1 /* CLOCK_MONOTONIC */, 0, (sl)ts, 0, 0);
}

int main(void) {
    sys(SYS_mkdirat, AT_FDCWD, (sl)"/proc", 0555, 0, 0);
    sys(SYS_mount, (sl)"proc", (sl)"/proc", (sl)"proc", 0, 0);
    out("\nAurora G1 rev 0: Linux user space is up (R1 core, RV32IMA, no MMU)\n");
    out("commands: npu, mic, info, irqs, poweroff, reboot\n");
    char line[64];
    for (;;) {
        out("g1> ");
        readline(line, sizeof line);
        if (streq(line, "npu")) npu_demo();
        else if (streq(line, "info")) info();
        else if (streq(line, "mic")) mic_demo();
        else if (streq(line, "irqs")) cat("/proc/interrupts", 10);
        else if (streq(line, "poweroff")) { out("powering off\n"); sleep_ms(300); sys(SYS_reboot, 0xfee1dead, 672274793, 0x4321fedc, 0, 0); }
        else if (streq(line, "reboot"))   { sys(SYS_reboot, 0xfee1dead, 672274793, 0x01234567, 0, 0); }
        else if (line[0]) { out("unknown command: "); out(line); out("\n"); }
    }
}

__asm__(".section .text.start\n.globl _start\n_start:\n call main\n li a7, 93\n ecall\n");
