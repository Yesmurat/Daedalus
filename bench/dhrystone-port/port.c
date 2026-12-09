/*
Dhrystone 2.1's port to the SoC (../dhrystone/, unmodified). It answers
the run count Dhrystone asks for (RUNS, from the Makefile), gives times()
the cycle counter - HZ is the clock rate, so Dhrystone's own figures are
in real time - and once main returns checks the final values Dhrystone
lists as "should be", then prints PASS or FAIL with the score:

	DMIPS/MHz = Dhrystones per second per MHz / 1757 (the VAX 11/780's)
*/
#include <stdio.h>
#include <string.h>
#include "dhry.h"
#include "runtime.h"

#ifndef RUNS
#error "build with -DRUNS=<runs through Dhrystone> (see the Makefile)"
#endif

#define STR_(x) #x
#define STR(x)  STR_(x)

// dhry_1.c's globals
extern Rec_Pointer Ptr_Glob, Next_Ptr_Glob;
extern int         Int_Glob;
extern Boolean     Bool_Glob;
extern char        Ch_1_Glob, Ch_2_Glob;
extern int         Arr_1_Glob[50];
extern int         Arr_2_Glob[50][50];

static uint64_t first, last;
static int      calls;

// Dhrystone calls it twice: before and after its timed loop
int times(struct tms *t) {

	uint64_t now = cycles();

	if (calls++ == 0) {
		first = now;
	}

	else {
		last = now;
	}

	t->tms_utime  = (long)now;
	t->tms_stime  = 0;
	t->tms_cutime = 0;
	t->tms_cstime = 0;
	return 0;

}

// The run count, for Dhrystone's scanf
int port_getc(void) {

	static const char answer[] = STR(RUNS) "\n";
	static unsigned at;

	if (at < sizeof answer - 1) {
		return answer[at++];
	}

	return -1;

}

static int record_ok(Rec_Pointer r, int enum_comp, int int_comp) {

	return r->Discr == Ident_1 && r->variant.var_1.Enum_Comp == enum_comp
		&& r->variant.var_1.Int_Comp == int_comp
		&& strcmp(r->variant.var_1.Str_Comp, "DHRYSTONE PROGRAM, SOME STRING") == 0;

}

void report(int code) {

	int ok = code == 0 && calls == 2
		&& Int_Glob == 5 && Bool_Glob == 1 && Ch_1_Glob == 'A' && Ch_2_Glob == 'B'
		&& Arr_1_Glob[8] == 7 && Arr_2_Glob[8][7] == RUNS + 10
		&& record_ok(Ptr_Glob, Ident_3, 17) && record_ok(Next_Ptr_Glob, Ident_2, 18);

	uint64_t n = last - first;

	if (!ok || n == 0) {
		printf("FAIL: Dhrystone's final values are wrong\n");
		return;
	}

	// thousandths of a DMIPS/MHz, rounded: RUNS * 10^6 / (n * 1757) * 1000
	uint64_t milli = ((uint64_t)RUNS * 1000000000ull + n * 1757 / 2) / (n * 1757);
	printf("PASS: Dhrystone 2.1, %d runs in %llu cycles (%llu per run): %llu.%03llu DMIPS/MHz\n",
		RUNS, (unsigned long long)n, (unsigned long long)(n / RUNS),
		(unsigned long long)(milli / 1000), (unsigned long long)(milli % 1000));

}
