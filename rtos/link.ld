/*
Linker script for FreeRTOS on the benchmark SoC (bench/Makefile): as
bench/coremark-port/link.ld, one RAM of 128 KB - code, constants, data, .bss.

The stack at RAM's top is main()'s, then the kernel's interrupt stack
(__freertos_irq_stack_top); tasks' stacks come from the heap.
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
	__freertos_irq_stack_top = __stack_top;

	/* main()'s stack, then the interrupt stack: room for it below the top */
	ASSERT(__bss_end <= __stack_top - 2K, "RAM full: no room for the stack")

	/DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame*) }
}
