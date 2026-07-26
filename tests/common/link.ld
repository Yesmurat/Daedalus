/* Linker script for the RV32I core's Harvard-style memories.
 *
 * imem and dmem are independent arrays, each addressed from byte 0 by
 * rtl/imem.sv / rtl/dmem.sv (DEPTH=2048 words = 8KB by default). DMEM's
 * origin below must match DMEM_ORIGIN in scripts/elf2hex.py and the
 * SIGNATURE_ADDR reserved at the top of that window in
 * tests/common/test_macros.h.
 */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    IMEM (rx) : ORIGIN = 0x00000000, LENGTH = 8K
    DMEM (rw) : ORIGIN = 0x00001000, LENGTH = 4K
}

SECTIONS
{
    .text : { *(.text*) } > IMEM
    .data : { *(.data*) *(.sdata*) } > DMEM
    .bss (NOLOAD) : { *(.bss*) *(.sbss*) *(COMMON) } > DMEM

    /DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame) }
}
