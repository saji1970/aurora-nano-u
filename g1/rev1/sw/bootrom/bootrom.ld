OUTPUT_ARCH(riscv)
ENTRY(_start)
SECTIONS {
  . = 0x10000;
  .text : { *(.text.start) *(.text*) *(.rodata*) *(.srodata*) }
  .data : { *(.data*) *(.sdata*) *(.bss*) *(.sbss*) }
  ASSERT(SIZEOF(.data) == 0, "the boot ROM has no writable data")
  ASSERT(. <= 0x12000, "the boot ROM is 8 KB")
  /DISCARD/ : { *(.comment) *(.note*) *(.eh_frame*) *(.riscv.attributes) }
}
