/*
picolibc's hooks for the SoC: stdin, stdout and stderr are one stream,
written to the UART and read from the port (port_getc). exit() ends in
_exit, which hands main's result to the port's report and halts.
*/
#include <stdio.h>
#include "soc.h"
#include "runtime.h"

static int uart_putc(char c, FILE *f) {

	(void)f;

	while (UART & UART_BUSY)
		;

	UART = (uint8_t)c;
	return (unsigned char)c;

}

static int port_getc_stream(FILE *f) {

	(void)f;
	return port_getc();

}

__attribute__((weak)) int port_getc(void) {

	return -1;

}

static FILE stream = FDEV_SETUP_STREAM(uart_putc, port_getc_stream, NULL, _FDEV_SETUP_RW);

FILE *const stdin  = &stream;
FILE *const stdout = &stream;
FILE *const stderr = &stream;

uint64_t cycles(void) {

#if __riscv_xlen == 64
	uint64_t now;
	__asm volatile ("rdcycle %0" : "=r"(now));

	return now;
#else
	uint32_t hi, lo, again;

	do {
		__asm volatile ("rdcycleh %0" : "=r"(hi));
		__asm volatile ("rdcycle %0" : "=r"(lo));
		__asm volatile ("rdcycleh %0" : "=r"(again));
	} while (again != hi); // the low word wrapped between the reads

	return ((uint64_t)hi << 32) | lo;
#endif

}

void _exit(int code) {

	report(code);

	for (;;)
		;

}
