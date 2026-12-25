/* Linker script for the riscv-tests: code at RAM's base (0x80000000, the
 * reset vector), data at 0x80002000, in the one RAM of rtl/core/top.sv and
 * sim/cache_top.sv - the same map Spike runs them in, for the golden-model
 * comparison. The data window's top word is SIGNATURE_ADDR
 * (tests/env/riscv_test.h), which the testbench watches.
 */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    CODE (rx) : ORIGIN = 0x80000000, LENGTH = 8K
    DATA (rw) : ORIGIN = 0x80002000, LENGTH = 4K
}

SECTIONS
{
    .text : { *(.text*) } > CODE
    .data : { *(.data*) *(.sdata*) } > DATA
    .bss (NOLOAD) : { *(.bss*) *(.sbss*) *(COMMON) } > DATA

    /DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame) }
}
