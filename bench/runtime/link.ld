/*
Linker script for picolibc programs on the benchmark SoC (bench/soc.mk):
as bench/link.ld - code in IMEM; constants and data in DMEM, preloaded
(IMEM isn't data-readable); DMEM's first 16 bytes left out (peripheral
stores alias there) - plus picolibc's thread-local block (its errno),
which start.S points tp at, and a heap for malloc, between .bss and the
stack.
*/
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
	IMEM (rx) : ORIGIN = 0x80000000, LENGTH = 64K
	DMEM (rw) : ORIGIN = 0x80010010, LENGTH = 64K - 16
}

STACK_SIZE = 8K;

SECTIONS
{
	.text : { *(.text.init) *(.text*) } > IMEM

	.data : {
		*(.rodata*) *(.srodata*)
		*(.data*) *(.sdata*)
		. = ALIGN(4);
	} > DMEM

	/* The thread-local block: initialized part (preloaded, as .data), then
	   the zeroed part, which takes no space by itself - .tbss_space holds
	   its room, and start.S zeroes it with .bss */
	.tdata : {
		*(.tdata .tdata.*)
		. = ALIGN(4);
	} > DMEM

	.tbss (NOLOAD) : { *(.tbss .tbss.*) *(.tcommon) } > DMEM
	.tbss_space (NOLOAD) : { . = ADDR(.tbss) + SIZEOF(.tbss); } > DMEM

	__tls_base  = ADDR(.tdata);
	__bss_start = ADDR(.tbss);

	.bss (NOLOAD) : {
		*(.sbss*) *(.bss*) *(COMMON)
		. = ALIGN(4);
		__bss_end = .;
	} > DMEM

	__heap_start = ALIGN(__bss_end, 16);
	__stack_top  = ORIGIN(DMEM) + LENGTH(DMEM);
	__heap_end   = __stack_top - STACK_SIZE;
	ASSERT(__heap_start <= __heap_end, "DMEM full: no room for the heap and stack")

	/DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame*) }
}
