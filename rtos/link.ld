/*
Linker script for FreeRTOS on the benchmark SoC (bench/Makefile): 32 KB
IMEM, 64 KB DMEM, in soc/soc.sv's memory map. As bench/link.ld: constants
go to DMEM (IMEM isn't data-readable), and DMEM's first 16 bytes are left
out (peripheral stores alias there).

The stack at DMEM's top is main()'s, then the kernel's interrupt stack
(__freertos_irq_stack_top); tasks' stacks come from the heap.
*/
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
	IMEM (rx) : ORIGIN = 0x80000000, LENGTH = 32K
	DMEM (rw) : ORIGIN = 0x80010010, LENGTH = 64K - 16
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
	__freertos_irq_stack_top = __stack_top;

	/* main()'s stack, then the interrupt stack: room for it below the top */
	ASSERT(__bss_end <= __stack_top - 2K, "DMEM full: no room for the stack")

	/DISCARD/ : { *(.riscv.attributes) *(.comment) *(.eh_frame*) }
}
