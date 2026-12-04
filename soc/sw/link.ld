/* Memory map of soc/soc.sv (4 KB IMEM / 4 KB DMEM at its default depths).
 * Code goes to IMEM; everything the data bus reads - constants included,
 * since IMEM isn't data-readable - goes to DMEM, merged into one .data
 * section so scripts/elf2hex.py's .data extraction picks it all up. */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
    IMEM (rx) : ORIGIN = 0x80000000, LENGTH = 4K
    DMEM (rw) : ORIGIN = 0x80010000, LENGTH = 4K
}

SECTIONS
{
    .text : { *(.text.init) *(.text*) } > IMEM

    .data : {
        *(.rodata*) *(.srodata*)
        *(.data*) *(.sdata*)
        . = ALIGN(4);
    } > DMEM

    .bss (NOLOAD) : {
        __bss_start = .;
        *(.sbss*) *(.bss*) *(COMMON)
        . = ALIGN(4);
        __bss_end = .;
    } > DMEM

    __stack_top = ORIGIN(DMEM) + LENGTH(DMEM);

    /DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame*) }
}
