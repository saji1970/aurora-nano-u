OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS {
  . = 0x80000000;
  .text.start : { *(.text.start) }
  . = ALIGN(0x1000);
  .tohost : { *(.tohost) }
  . = ALIGN(0x1000);
  .text : { *(.text*) }
  .rodata : { *(.rodata*) *(.srodata*) }
  .data : { *(.data*) *(.sdata*) }
  . = ALIGN(64);
  __bss_start = .;
  .bss (NOLOAD) : { *(.bss*) *(.sbss*) *(COMMON) }
  . = ALIGN(8);
  __bss_end = .;
  .job 0x82000000 : { *(.job) }
}
