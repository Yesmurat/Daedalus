/*
Embench-IoT's board support for the SoC (vendor/embench-iot, unmodified):
the cycle counter around benchmark(), then a PASS or FAIL line with the
cycles, from main's result - 0 when verify_benchmark accepted it. Built
with CPU_MHZ=1, so cycles / 1000 is Embench's time in milliseconds
(scripts/embench.py turns that into its score).
*/
#include <stdio.h>
#include "support.h"
#include "runtime.h"

#ifndef BENCH_NAME
#error "build with -DBENCH_NAME=<benchmark> (see the Makefile)"
#endif

#define STR_(x) #x
#define STR(x)  STR_(x)

static uint64_t start, stop;

void initialise_board(void) {

}

void __attribute__((noinline)) start_trigger(void) {

	start = cycles();

}

void __attribute__((noinline)) stop_trigger(void) {

	stop = cycles();

}

void report(int code) {

	if (code != 0 || stop <= start) {
		printf("FAIL: %s: wrong result\n", STR(BENCH_NAME));
		return;
	}

	printf("PASS: %s: %llu cycles\n", STR(BENCH_NAME), (unsigned long long)(stop - start));

}
