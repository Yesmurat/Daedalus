/*
Linker script for picolibc programs on the benchmark SoC (bench/soc.mk):
as bench/coremark-port/link.ld - one RAM: code, constants, data, .bss -
plus picolibc's thread-local block (its errno), which start.S points tp
at, and a heap for malloc, between .bss and the stack.
*/
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
	RAM (rwx) : ORIGIN = 0x80000000, LENGTH = 128K
}

STACK_SIZE = 8K;

SECTIONS
{
	.text   : { *(.text.init) *(.text*) } > RAM
	.rodata : { *(.rodata*) *(.srodata*) } > RAM

	.data : {
		*(.data*) *(.sdata*)
		. = ALIGN(4);
	} > RAM

	/* The thread-local block: initialized part (loaded, as .data), then
	   the zeroed part, which takes no space by itself - .tbss_space holds
	   its room, and start.S zeroes it with .bss */
	.tdata : {
		*(.tdata .tdata.*)
		. = ALIGN(4);
	} > RAM

	.tbss (NOLOAD) : { *(.tbss .tbss.*) *(.tcommon) } > RAM
	.tbss_space (NOLOAD) : { . = ADDR(.tbss) + SIZEOF(.tbss); } > RAM

	__tls_base  = ADDR(.tdata);
	__bss_start = ADDR(.tbss);

	.bss (NOLOAD) : {
		*(.sbss*) *(.bss*) *(COMMON)
		. = ALIGN(4);
		__bss_end = .;
	} > RAM

	__heap_start = ALIGN(__bss_end, 16);
	__stack_top  = ORIGIN(RAM) + LENGTH(RAM);
	__heap_end   = __stack_top - STACK_SIZE;
	ASSERT(__heap_start <= __heap_end, "RAM full: no room for the heap and stack")

	/DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame*) }
}
