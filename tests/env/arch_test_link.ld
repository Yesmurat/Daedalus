/* Linker script for riscv-arch-test's rv64i_m/I and M suites: as
 * tests/env/link.ld, but sized for their far larger generated code (the
 * largest, divu-01, ~45K of .text and ~11K of data; see
 * tests/riscv-arch-test/README.md for the tests left out) - data starts
 * at 0x8000C000, with scripts/arch_test_diff.py's Spike `-m` window to
 * match.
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
