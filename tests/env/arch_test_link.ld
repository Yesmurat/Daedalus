/* Linker script for riscv-arch-test's rv32i_m/I and M suites: as
 * tests/env/link.ld, but sized for their far larger generated code (the
 * largest vendored here, sltu-01, is ~15.4K of .text; see
 * tests/riscv-arch-test/README.md for the tests left out) - data starts
 * at 0x80008000, with scripts/arch_test_diff.py's Spike `-m` window to
 * match.
 */
OUTPUT_ARCH(riscv)
ENTRY(rvtest_entry_point)

MEMORY
{
    CODE (rx) : ORIGIN = 0x80000000, LENGTH = 32K
    DATA (rw) : ORIGIN = 0x80008000, LENGTH = 8K
}

SECTIONS
{
    /* .text.init first: it holds rvtest_entry_point */
    .text : { *(.text.init) *(.text) } > CODE
    .data : { *(.data) *(.data.string) } > DATA
    .bss (NOLOAD) : { *(.bss) *(COMMON) } > DATA

    /DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame) }
}
