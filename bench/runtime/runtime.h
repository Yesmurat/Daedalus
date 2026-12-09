/*
The runtime for programs built with picolibc (runtime.c, start.S, link.ld):
stdio over the UART, the cycle counter, and a report once main returns.
*/
#ifndef RUNTIME_H
#define RUNTIME_H

#include <stdint.h>

uint64_t cycles(void);    // the cycle counter (rdcycle, 64 bits)

// Each program's port: called with main's return value, prints its PASS or
// FAIL line (bench/sim_main.cpp stops on it)
void report(int code);

// A port can feed stdin (Dhrystone reads its run count): the next character,
// or -1 for end of input
int port_getc(void);

#endif
