// Startup: set up the stack, zero .bss, run main. .data needs no copying:
// DMEM is preloaded with it, from the program's memory image (see
// bench/link.ld) - but that also means a reset doesn't restore it, so
// software mustn't count on writable initialized globals after a reset.
    .section .text.init
    .globl _start
_start:
    la   sp, __stack_top
    la   t0, __bss_start
    la   t1, __bss_end
1:  bgeu t0, t1, 2f
    sw   zero, 0(t0)
    addi t0, t0, 4
    j    1b
2:  call main
3:  j    3b
