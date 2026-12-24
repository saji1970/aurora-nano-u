// Bare-metal program: find a 5G cell in the samples the simulator plays, print what it broadcasts.
#include "../baremetal/g1.h"
#include "nr_rx.h"

static void putc_(char c) { while (!(UART_LSR & 0x20)) ; UART_THR = (uint8_t)c; }
static void puts_(const char *s) { while (*s) putc_(*s++); }
static void putdec(int32_t v) {
    char b[12]; int n = 0; uint32_t u = v < 0 ? -(uint32_t)v : (uint32_t)v;
    if (v < 0) putc_('-');
    do { b[n++] = (char)('0' + u % 10); u /= 10; } while (u);
    while (n) putc_(b[--n]);
}
static void kv(const char *k, int32_t v) { puts_(k); putdec(v); }

uint32_t trap_handler(uint32_t cause, uint32_t epc, uint32_t tval, uint32_t *frame) {
    (void)frame; (void)tval;
    kv("TRAP cause ", (int32_t)cause); kv(" pc ", (int32_t)epc); puts_("\n");
    REG32(G1_SYSCON) = 0x1FA00;
    for (;;) ;
}

int main(void) {
    nr_cell_t c;
    uint32_t t0, t1;
    __asm__ volatile("csrr %0, mcycle" : "=r"(t0));
    int ok = nr_find_cell(&c, 40000);                      // about 5 ms of signal
    __asm__ volatile("csrr %0, mcycle" : "=r"(t1));
    if (!ok) { kv("NOCELL\n# peaks tried ", (int32_t)c.peaks); puts_("\n"); return 0; }
    kv("PCI=", c.pci); kv(" SSB=", c.ssb_index); kv(" SFN=", c.sfn); kv(" HRF=", c.hrf);
    kv(" SCS=", c.scs_common); kv(" KSSB=", c.kssb); kv(" DMRS=", c.dmrs_pos); kv(" PDCCH=", c.pdcch_cfg);
    kv(" BARRED=", c.barred); kv(" INTRA=", c.intra_freq);
    kv("\n# carrier offset Hz ", c.cfo_hz); kv(", SSS score ", (int32_t)c.sss_best);
    kv(" runner-up ", (int32_t)c.sss_second); kv(", peaks tried ", (int32_t)c.peaks);
    kv(", cycles ", (int32_t)(t1 - t0)); puts_("\n");
    return 0;
}
