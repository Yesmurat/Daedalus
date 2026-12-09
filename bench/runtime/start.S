/*
Startup for picolibc programs: the stack, tp at the thread-local block
(picolibc's errno), .bss zeroed (the block's zeroed part with it), then
main, and exit with its result (picolibc flushes stdout, then _exit
reports it, see runtime.c). .data is preloaded into DMEM (link.ld).
*/
	.section .text.init
	.globl _start
_start:
	la   sp, __stack_top
	la   tp, __tls_base
	la   t0, __bss_start
	la   t1, __bss_end
1:	bgeu t0, t1, 2f
	sw   zero, 0(t0)
	addi t0, t0, 4
	j    1b
2:	call main
	call exit
3:	j    3b
