/* Linker script for riscv-arch-test's rv32i_m/I suite, mirroring
 * tests/env/link.ld's memory map (see that file's header comment for why
 * it's laid out this way) but sized differently: riscv_ctg-generated
 * coverage tests compile to far more code than riscv-tests' hand-written
 * ones (the largest vendored here, sltu-01, is ~15.4K of .text) - see
 * tests/riscv-arch-test/README.md for the tests left out because even this
 * doesn't cover them. IMEM's 32K matches rtl/memory/instruction_mem.sv's
 * DEPTH; DMEM's origin sits right after it instead of riscv-tests' 0x2000,
 * with scripts/arch_test_diff.py's Spike `-m` window widened to match.
 */
OUTPUT_ARCH(riscv)
ENTRY(rvtest_entry_point)

MEMORY
{
    IMEM (rx) : ORIGIN = 0x80000000, LENGTH = 32K
    DMEM (rw) : ORIGIN = 0x80008000, LENGTH = 8K
}

SECTIONS
{
    /* .text.init first (it holds rvtest_entry_point) and .text merged into
     * one output section, same as tests/env/link.ld's *(.text*) - keeps
     * elf2hex.py's single ".text" extraction working unmodified. */
    .text : { *(.text.init) *(.text) } > IMEM
    .data : { *(.data) *(.data.string) } > DMEM
    .bss (NOLOAD) : { *(.bss) *(COMMON) } > DMEM

    /DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame) }
}
