/* Linker script for the RV32I core's Harvard-style memories.
 *
 * imem and dmem are independent physical arrays in the RTL
 * (rtl/memory/instruction_mem.sv, DEPTH=8192 words/32KB;
 * rtl/memory/data_mem.sv, DEPTH=4096 words/16KB), each addressed
 * from byte 0 internally - the RTL just decodes the low bits of whatever
 * address arrives on each memory's own bus, truncating everything above
 * that. But this address MAP (as opposed to the RTL's internal indexing) is
 * written as one unified, non-overlapping space starting at the standard
 * RISC-V bare-metal RAM base (0x80000000, matching upstream riscv-tests and
 * the RTL's own RESET_VECTOR default): it's what lets the exact same
 * compiled ELF also run on a real, single-address-space reference model
 * like Spike for golden-model comparison, instead of only this core.
 *
 * DMEM's origin below must match DEFAULT_DMEM_ORIGIN in scripts/elf2hex.py and the
 * SIGNATURE_ADDR reserved at the top of that window in
 * tests/env/riscv_test.h.
 */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    IMEM (rx) : ORIGIN = 0x80000000, LENGTH = 8K
    DMEM (rw) : ORIGIN = 0x80002000, LENGTH = 4K
}

SECTIONS
{
    .text : { *(.text*) } > IMEM
    .data : { *(.data*) *(.sdata*) } > DMEM
    .bss (NOLOAD) : { *(.bss*) *(.sbss*) *(COMMON) } > DMEM

    /DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame) }
}
