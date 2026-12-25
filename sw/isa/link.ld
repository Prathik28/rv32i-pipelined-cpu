/* Linker script for the official riscv-tests on this core: everything in the first 4 KiB,
   which is where the core can fetch from. The test sources and environment are unmodified. */
OUTPUT_ARCH("riscv")
ENTRY(_start)
SECTIONS
{
  . = 0x00000000;
  .text.init : { *(.text.init) }
  .text      : { *(.text*) }
  . = ALIGN(64);
  .tohost    : { *(.tohost) }
  .data      : { *(.data*) *(.rodata*) *(.sdata*) }
  .bss       : { *(.bss*) *(.sbss*) }
  _end = .;
  ASSERT(_end <= 0x1000, "test does not fit in the core's 4 KiB")
}
