/* RISC-V custom instruction helpers (own version; the original repository is gone) */
#ifndef XC_H
#define XC_H
#define XC_S1(x) XC_S(x)
#define XC_S(x) #x
#define XC_OP3 0x7b
#define ROCC_INSTRUCTION_0_R_R(x, a, b, f) { asm volatile(".insn r 0x7b, 3, " XC_S1(f) ", x0, %0, %1" :: "r"((uint64_t)(a)), "r"((uint64_t)(b)) : "memory"); }
#define ROCC_INSTRUCTION(x, d, a, b, f) { asm volatile(".insn r 0x7b, 7, " XC_S1(f) ", %0, %1, %2" : "=r"(d) : "r"((uint64_t)(a)), "r"((uint64_t)(b)) : "memory"); }
#define ROCC_INSTRUCTION_D(x, d, f) { asm volatile(".insn r 0x7b, 4, " XC_S1(f) ", %0, x0, x0" : "=r"(d) :: "memory"); }
#define ROCC_INSTRUCTION_RD_RS1_RS2(x, d, a, b, f) ROCC_INSTRUCTION(x, d, a, b, f)
#endif
