#include "coremark.h"
#include <stdint.h>
#ifndef ITERATIONS
#define ITERATIONS 4
#endif
volatile ee_s32 seed1_volatile = 0, seed2_volatile = 0, seed3_volatile = 0x66, seed4_volatile = ITERATIONS, seed5_volatile = 0;
ee_u32 default_num_contexts = 1;
unsigned long cm_cycles, cm_instr; int cm_iter = ITERATIONS, cm_ok;
static unsigned long c0, c1, i0, i1;
void start_time(void) { asm volatile("csrr %0, minstret" : "=r"(i0)); asm volatile("fence; csrr %0, mcycle" : "=r"(c0)); }
void stop_time(void) { asm volatile("fence; csrr %0, mcycle" : "=r"(c1)); asm volatile("csrr %0, minstret" : "=r"(i1)); cm_cycles = c1 - c0; cm_instr = i1 - i0; }
CORE_TICKS get_time(void) { return cm_cycles; }
secs_ret time_in_secs(CORE_TICKS t) { return t / 1000000; }
void portable_init(core_portable *p, int *argc, char *argv[]) { p->portable_id = 1; }
void portable_fini(core_portable *p) { p->portable_id = 0; }
/* the reports go nowhere except the CRC errors, which are counted */
int cm_err; int cm_printf(const char *f, ...) { if (f[0] == '[') for (const char *q = f; *q; q++) if (q[0]=='E' && q[1]=='R' && q[2]=='R') cm_err++; return 0; }
int cm_main(void);
int coremark_run(void) { cm_err = 0; cm_main(); cm_ok = !cm_err; return 0; }
