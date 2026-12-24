// Aurora G1 revision-0 self tests (bare metal, machine mode).
// Runs on the R1 core in simulation and on the FPGA; prints to the console
// UART and reports pass/fail through the syscon.
#include "g1.h"

static void putc_(char c) { while (!(UART_LSR & 0x20)) ; UART_THR = (uint8_t)c; }
static void puts_(const char *s) { while (*s) putc_(*s++); }
static void puthex(uint32_t v) {
    puts_("0x");
    for (int i = 7; i >= 0; i--) putc_("0123456789abcdef"[(v >> (4 * i)) & 15]);
}
static void putdec(int32_t v) {
    char b[12]; int n = 0; uint32_t u = v < 0 ? -(uint32_t)v : (uint32_t)v;
    if (v < 0) putc_('-');
    do { b[n++] = '0' + u % 10; u /= 10; } while (u);
    while (n) putc_(b[--n]);
}

static int fails;
static void check(const char *name, uint32_t got, uint32_t want) {
    if (got != want) {
        puts_("  FAIL "); puts_(name); puts_(": got "); puthex(got); puts_(" want "); puthex(want); puts_("\n");
        fails++;
    }
}
static void section(const char *s) { puts_("[test] "); puts_(s); puts_("\n"); }

// ---------------------------------------------------------------- traps
static volatile uint32_t last_cause, last_tval, timer_hits, trap_count;
static volatile uint32_t u_resume;
static volatile uint32_t ext_irqs, ext_last;

#define csr_read(r)  ({ uint32_t _v; __asm__ volatile("csrr %0, " #r : "=r"(_v)); _v; })
#define csr_write(r, v) __asm__ volatile("csrw " #r ", %0" :: "r"(v))
#define csr_set(r, v)   __asm__ volatile("csrs " #r ", %0" :: "r"(v))
#define csr_clear(r, v) __asm__ volatile("csrc " #r ", %0" :: "r"(v))

uint32_t trap_handler(uint32_t cause, uint32_t epc, uint32_t tval, uint32_t *frame) {
    (void)frame;
    trap_count++;
    if (cause & 0x80000000u) {
        if ((cause & 0xff) == 7) {           // machine timer
            timer_hits++;
            CLINT_MTIMECMPH = 0xFFFFFFFFu; CLINT_MTIMECMP = 0xFFFFFFFFu;
        } else if ((cause & 0xff) == 11) {   // machine external, through the PLIC
            uint32_t id = PLIC_CLAIM;
            ext_irqs++; ext_last = id;
            if (id == IRQ_NPU) NPU_IRQEN = 0;          // quiet the source
            PLIC_CLAIM = id;                            // complete
        } else if ((cause & 0xff) == 3) {    // machine software
            CLINT_MSIP = 0;
            timer_hits += 100;
        }
        return epc;
    }
    last_cause = cause; last_tval = tval;
    if (cause == 8) {                        // ecall from user mode: back to machine mode
        csr_set(mstatus, 0x1800);
        return u_resume;
    }
    return epc + 4;
}

// ---------------------------------------------------------------- tests
static void test_alu(void) {
    section("integer and M extension");
    volatile int32_t a = -7, b = 2, z = 0, mn = (int32_t)0x80000000, m1 = -1;
    volatile uint32_t ua = 0xFFFFFFF0u, ub = 3;
    check("mul",    (uint32_t)(a * b), (uint32_t)-14);
    check("div",    (uint32_t)(a / b), (uint32_t)-3);
    check("rem",    (uint32_t)(a % b), (uint32_t)-1);
    check("divu",   ua / ub, 0x55555550u);
    check("remu",   ua % ub, 0u);
    uint32_t r;
    __asm__ volatile("div %0, %1, %2" : "=r"(r) : "r"(a), "r"(z));  check("div0",  r, 0xFFFFFFFFu);
    __asm__ volatile("rem %0, %1, %2" : "=r"(r) : "r"(a), "r"(z));  check("rem0",  r, (uint32_t)-7);
    __asm__ volatile("div %0, %1, %2" : "=r"(r) : "r"(mn), "r"(m1)); check("divov", r, 0x80000000u);
    __asm__ volatile("rem %0, %1, %2" : "=r"(r) : "r"(mn), "r"(m1)); check("remov", r, 0u);
    __asm__ volatile("mulh %0, %1, %2"   : "=r"(r) : "r"(mn), "r"(mn)); check("mulh",   r, 0x40000000u);
    __asm__ volatile("mulhu %0, %1, %2"  : "=r"(r) : "r"(ua), "r"(ua)); check("mulhu",  r, 0xFFFFFFE0u);
    __asm__ volatile("mulhsu %0, %1, %2" : "=r"(r) : "r"(m1), "r"(ua)); check("mulhsu", r, 0xFFFFFFFFu);
    check("sra", (uint32_t)(mn >> 4), 0xF8000000u);
    check("srl", 0x80000000u >> (uint32_t)b, 0x20000000u);
    check("slt", (uint32_t)(a < b), 1u);
    check("sltu", (uint32_t)((uint32_t)a < (uint32_t)b), 0u);
}

static void test_amo(void) {
    section("A extension (LR/SC, AMOs)");
    static volatile uint32_t word;
    uint32_t old, sc;
    word = 5;
    __asm__ volatile("amoadd.w %0, %2, (%1)" : "=r"(old) : "r"(&word), "r"(10) : "memory");
    check("amoadd old", old, 5); check("amoadd new", word, 15);
    __asm__ volatile("amoswap.w %0, %2, (%1)" : "=r"(old) : "r"(&word), "r"(7) : "memory");
    check("amoswap", word, 7);
    __asm__ volatile("amomax.w %0, %2, (%1)" : "=r"(old) : "r"(&word), "r"(-3) : "memory");
    check("amomax", word, 7);
    __asm__ volatile("amomaxu.w %0, %2, (%1)" : "=r"(old) : "r"(&word), "r"(-3) : "memory");
    check("amomaxu", word, (uint32_t)-3);
    __asm__ volatile("lr.w %0, (%2)\n sc.w %1, %3, (%2)" : "=&r"(old), "=&r"(sc) : "r"(&word), "r"(42) : "memory");
    check("lr", old, (uint32_t)-3); check("sc ok", sc, 0); check("sc data", word, 42);
    __asm__ volatile("sc.w %0, %2, (%1)" : "=r"(sc) : "r"(&word), "r"(1) : "memory");
    check("sc fail", sc, 1); check("sc kept", word, 42);
}

static void test_traps(void) {
    section("exceptions");
    volatile uint32_t buf[2] = {0x11223344u, 0x55667788u};
    uint32_t v;
    last_cause = 99;
    __asm__ volatile("lw %0, 1(%1)" : "=r"(v) : "r"(buf) : "memory");
    check("misaligned load cause", last_cause, 4);
    check("misaligned load tval", last_tval, (uint32_t)buf + 1);
    __asm__ volatile(".word 0xffffffff");
    check("illegal cause", last_cause, 2);
    __asm__ volatile("lw %0, 0(%1)" : "=r"(v) : "r"(0x30000000u) : "memory");
    check("access fault cause", last_cause, 5);
    __asm__ volatile("ecall");
    check("ecall M cause", last_cause, 11);
    // drop to user mode, ecall back
    extern void user_entry(void);
    __asm__ volatile(
        "la t0, 1f\n sw t0, %0\n"
        "la t0, user_entry\n csrw mepc, t0\n"
        "li t0, 0x1800\n csrc mstatus, t0\n"
        "mret\n"
        "1:\n" : "=m"(u_resume) :: "t0", "memory");
    check("ecall U cause", last_cause, 8);
    (void)csr_read(mstatus);   // traps (cause 2) unless we are back in machine mode
    check("back in machine mode", last_cause, 8);
    check("misa", csr_read(misa), 0x40101101u);
    check("mimpid", csr_read(mimpid), 0x47310001u);
}
__asm__(".globl user_entry\nuser_entry:\n li a7, 1\n ecall\n j .\n");

static void test_timer(void) {
    section("CLINT timer and software interrupts");
    uint32_t t0 = CLINT_MTIME;
    CLINT_MTIMECMPH = 0; CLINT_MTIMECMP = t0 + 20;
    timer_hits = 0;
    csr_set(mie, 0x88);
    csr_set(mstatus, 0x8);
    uint32_t spins = 0;
    while (timer_hits == 0 && spins < 200000) spins++;
    check("timer interrupt", timer_hits, 1);
    // WFI wakes on the next timer interrupt
    CLINT_MTIMECMP = 0xFFFFFFFFu; CLINT_MTIMECMPH = 0; CLINT_MTIMECMP = CLINT_MTIME + 5;
    __asm__ volatile("wfi");
    check("wfi wake", timer_hits, 2);
    CLINT_MSIP = 1;
    for (volatile int i = 0; i < 10; i++) ;
    check("software interrupt", timer_hits, 102);
    csr_clear(mstatus, 0x8);
    puts_("  mtime ticks during test: "); putdec((int32_t)(CLINT_MTIME - t0)); puts_("\n");
}

static void test_npu(void) {
    section("Aurora-Nano NPU: y = W x, 8 rows x 16 columns, INT8");
    check("npu id", NPU_ID, 0xA5);
    enum { R = 8, C = 16 };
    int8_t W[R][C], x[C];
    for (int r = 0; r < R; r++) for (int c = 0; c < C; c++) W[r][c] = (int8_t)((r * 7 + c * 13) % 41 - 20);
    for (int c = 0; c < C; c++) x[c] = (int8_t)((c * 5) % 23 - 11);
    // weight layout: row r, chunk k -> 8-byte word (r * chunks + k)
    for (int r = 0; r < R; r++)
        for (int c = 0; c < C; c += 4) {
            uint32_t w = 0;
            for (int i = 0; i < 4; i++) w |= (uint32_t)(uint8_t)W[r][c + i] << (8 * i);
            REG32(NPU_W(r * C + c)) = w;
        }
    for (int c = 0; c < C; c += 4) {
        uint32_t w = 0;
        for (int i = 0; i < 4; i++) w |= (uint32_t)(uint8_t)x[c + i] << (8 * i);
        REG32(NPU_X(c)) = w;
    }
    NPU_WBASE = 0;
    uint32_t t0 = csr_read(mcycle);
    NPU_CTRL = (3u << 24) | ((C / 8) << 16) | (R << 8) | 1;   // shift 3, start
    while (NPU_STATUS & 1) ;
    uint32_t t1 = csr_read(mcycle);
    check("npu done", NPU_STATUS & 2, 2);
    for (int r = 0; r < R; r++) {
        int32_t acc = 0;
        for (int c = 0; c < C; c++) acc += W[r][c] * x[c];
        check("npu acc", NPU_ACC(r), (uint32_t)acc);
        int32_t q = (acc + 4) >> 3;
        if (q > 127) q = 127;
        if (q < -128) q = -128;
        check("npu q", REG8(NPU_Q(r)), (uint8_t)q);
        if (r < 3) { puts_("  y["); putdec(r); puts_("] = "); putdec(acc); puts_("\n"); }
    }
    puts_("  NPU run took "); putdec((int32_t)(t1 - t0)); puts_(" cycles including polling\n");
}

static void test_gpu_slot(void) {
    section("GPU slot");
    check("gpu id", GPU_ID, 0x30555047u);
    check("gpu present", GPU_STATUS & 1, 0);
    GPU_SCRATCH = 0xC0FFEE11u;
    check("gpu scratch", GPU_SCRATCH, 0xC0FFEE11u);
    puts_("  GPU slot answers; no GPU core in revision 0 (Vortex is next)\n");
}

static void test_modem(void) {
    section("5G modem subsystem: receiver registers and baseband slot");
    check("modem id", MDM_ID, 0x354D444Du);
    check("modem caps", MDM_CAPS, 1);                 // our receiver, no licensed baseband
    // FFT engine on the captured (silent) ring: the event fires and the interrupt reaches the PLIC
    MDM_EVENT = 7; MDM_IRQEN = MDM_EV_FFT;
    MDM_CTRL = MDM_START_FFT;
    check("fft busy", (MDM_STATUS >> 3) & 1, 1);
    while (!(MDM_EVENT & MDM_EV_FFT)) ;
    check("modem irq pending", (PLIC_PENDING >> IRQ_MODEM) & 1, 1);
    MDM_IRQEN = 0; MDM_EVENT = 7;
    // SSS engine: feed it the sequence for NID1 = 0, NID2 = 0 (both m-sequences unshifted)
    static uint8_t x0[134] = {1}, x1[134] = {1};
    for (int i = 0; i < 127; i++) { x0[i + 7] = x0[i + 4] ^ x0[i]; x1[i + 7] = x1[i + 1] ^ x1[i]; }
    for (int i = 0; i < 127; i++) MDM_SSS_SOFT(i) = (uint32_t)((x0[i] ^ x1[i]) ? -100 : 100);
    MDM_CTRL = MDM_START_SSS;
    while (!(MDM_EVENT & MDM_EV_SSS)) ;
    check("sss nid1", MDM_SSS_NID1, 0);
    check("sss score", MDM_SSS_BEST, 12700);
    // baseband slot: power-up sequence, then the mailbox (looped back, no baseband inside)
    check("slot id", BBS_ID, 0x30534242u);
    check("slot off", BBS_STATUS, 0);
    BBS_PWR = 0x9;                                    // power on, still isolated
    while (!(BBS_STATUS & 2)) ;
    BBS_PWR = 0x3; BBS_PWR = 0x7;                     // clock on, isolation off; then reset released
    check("slot running, not present", BBS_STATUS, 6);
    for (uint32_t i = 0; i < 5; i++) BBS_TX = 0xA0000000u + i;
    for (volatile int i = 0; i < 5; i++) ;
    check("mailbox level", BBS_LEVELS, 0x500);
    for (uint32_t i = 0; i < 5; i++) check("mailbox data", BBS_RX, 0xA0000000u + i);
    check("mailbox empty", BBS_LEVELS, 0);
    BBS_PWR = 0x8;
}

static void test_plic(void) {
    section("PLIC: NPU done interrupt");
    PLIC_PRIO(IRQ_NPU) = 3; PLIC_THRESHOLD = 0; PLIC_ENABLE = 1u << IRQ_NPU;
    ext_irqs = 0; ext_last = 0;
    csr_set(mie, 0x800);
    csr_set(mstatus, 0x8);
    NPU_IRQEN = 1;                                   // DONE is still set from the NPU test
    for (volatile int i = 0; i < 50 && ext_irqs == 0; i++) ;
    check("external interrupts", ext_irqs, 1);
    check("claimed id", ext_last, IRQ_NPU);
    check("pending clear", PLIC_PENDING & (1u << IRQ_NPU), 0);
    PLIC_THRESHOLD = 3;                              // masked by threshold
    NPU_IRQEN = 1;
    for (volatile int i = 0; i < 50; i++) ;
    check("threshold masks", ext_irqs, 1);
    check("still pending", (PLIC_PENDING >> IRQ_NPU) & 1, 1);
    PLIC_THRESHOLD = 0;
    for (volatile int i = 0; i < 50 && ext_irqs == 1; i++) ;
    check("taken after threshold drop", ext_irqs, 2);
    csr_clear(mstatus, 0x8);
    csr_clear(mie, 0x800);
}

static void test_audio(void) {
    section("audio: I2S out and PDM microphone in");
    check("audio id", AUD_ID, 0x30445541u);
    // I2S: send three stereo frames; the codec model on GPIO_IN returns the last one
    AUD_BCLKDIV = 2;
    AUD_TXDATA = 0x12345678u; AUD_TXDATA = 0x7FFF8001u; AUD_TXDATA = 0xCAFE0BEEu;
    AUD_CTRL = 1;
    uint32_t spins = 0;
    while ((AUD_STATUS & 0x3F) && spins < 100000) spins++;
    for (volatile int i = 0; i < 400; i++) ;          // let the last frame finish
    check("i2s fifo drained", AUD_STATUS & 0x3F, 0);
    check("i2s frame at codec", SYS_GPIO_IN, 0xCAFE0BEEu);
    // PDM: the microphone model sends a +0.5 level; CIC output ~ +16384
    AUD_PDMDIV = 1;
    AUD_CTRL = 2;
    while (((AUD_STATUS >> 16) & 0x3F) < 24) ;
    int32_t s = 0;
    puts_("  samples:");
    for (int i = 0; i < 24; i++) { int32_t v = (int32_t)AUD_RXDATA; puts_(" "); putdec(v); if (i >= 16) s += v; }
    puts_("\n");
    int32_t avg = s / 8;  // the CIC and its pipeline settle within the first 8 samples
    puts_("  PDM microphone level (8-sample average): "); putdec(avg); puts_(" (expect ~16384)\n");
    check("pdm level in range", (uint32_t)(avg > 15800 && avg < 17000), 1);
    AUD_CTRL = 0;
}

int main(void) {
    puts_("\nAurora G1 rev 0 self test, R1 core (RV32IMA), hart ");
    putdec((int32_t)csr_read(mhartid)); puts_("\n");
    test_alu();
    test_amo();
    test_traps();
    test_timer();
    test_npu();
    test_gpu_slot();
    test_modem();
    test_plic();
    test_audio();
    puts_("instructions retired: "); putdec((int32_t)csr_read(minstret));
    puts_(", cycles: "); putdec((int32_t)csr_read(mcycle)); puts_("\n");
    if (fails) { puts_("RESULT: FAIL ("); putdec(fails); puts_(")\n"); return fails; }
    puts_("RESULT: PASS\n");
    return 0;
}
