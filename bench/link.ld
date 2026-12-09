/*
Linker script for CoreMark on the benchmark SoC (bench/Makefile): one RAM,
128 KB at 0x8000_0000 (soc/soc.sv, bench/soc.mk) - code, constants, data,
.bss, and the stack at the top.
*/
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
	RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 128K
}

SECTIONS
{
	.text   : { *(.text.init) *(.text*) } > RAM
	.rodata : { *(.rodata*) *(.srodata*) } > RAM

	.data : {
		*(.data*) *(.sdata*)
		. = ALIGN(4);
	} > RAM

	.bss (NOLOAD) : {
		__bss_start = .;
		*(.sbss*) *(.bss*) *(COMMON)
		. = ALIGN(4);
		__bss_end = .;
	} > RAM

	__stack_top = ORIGIN(RAM) + LENGTH(RAM);

	/DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame*) }
}
