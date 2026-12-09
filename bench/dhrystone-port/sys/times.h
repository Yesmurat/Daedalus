/*
In place of picolibc's sys/times.h, for Dhrystone: the struct only.
dhry_1.c declares times() itself (`extern int times ();`), which picolibc's
prototype would clash with. port.c implements it with the cycle counter.
*/
#ifndef SYS_TIMES_H
#define SYS_TIMES_H

struct tms {
	long tms_utime;
	long tms_stime;
	long tms_cutime;
	long tms_cstime;
};

#endif
