/* As arch_test_link.ld, for the rv64i_m suites: their code and data are
 * bigger (the largest, divu-01, ~45K of .text and ~11K of data).
 */
OUTPUT_ARCH(riscv)
ENTRY(rvtest_entry_point)

MEMORY
{
    CODE (rx) : ORIGIN = 0x80000000, LENGTH = 48K
    DATA (rw) : ORIGIN = 0x8000C000, LENGTH = 16K
}

SECTIONS
{
    /* .text.init first: it holds rvtest_entry_point */
    .text : { *(.text.init) *(.text) } > CODE
    .data : { *(.data) *(.data.string) } > DATA
    .bss (NOLOAD) : { *(.bss) *(COMMON) } > DATA

    /DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame) }
}
