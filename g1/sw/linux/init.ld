/* Everything in one position-independent block after the 64-byte bFLT header. */
OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS {
  . = 0x40;
  .text : { *(.text.start) *(.text*) *(.rodata*) *(.srodata*) *(.data*) *(.sdata*)
            *(.sbss*) *(.bss*) *(COMMON) . = ALIGN(16); }
  /DISCARD/ : { *(.comment) *(.riscv.attributes) *(.note*) *(.eh_frame*) }
}
