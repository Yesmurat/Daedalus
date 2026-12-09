/*
Output over the SoC's UART, interrupt-driven: tasks queue characters, and
the UART-ready interrupt (soc.h's IRQ_EN) sends them.
*/
#ifndef CONSOLE_H
#define CONSOLE_H

#include <stdint.h>

void console_init(void);
void console_printf(const char *fmt, ...); // %d %u %x %s %c, width with 0 pad; whole lines don't interleave
void console_isr(void);                    // from the kernel's interrupt handler
void console_panic(const char *fmt, ...) __attribute__((noreturn)); // polled, interrupts off; then halts

#endif
