/*
Startup: traps to the kernel's handler (direct mode), the stack, .bss
zeroed, then main. Interrupts stay off (mstatus.MIE = 0 from reset) until
the first task starts. .data is preloaded into DMEM (link.ld).
*/
	.section .text.init
	.globl _start
_start:
	la   t0, freertos_risc_v_trap_handler
	csrw mtvec, t0
	la   sp, __stack_top
	la   t0, __bss_start
	la   t1, __bss_end
1:	bgeu t0, t1, 2f
	sw   zero, 0(t0)
	addi t0, t0, 4
	j    1b
2:	call main
3:	j    3b
