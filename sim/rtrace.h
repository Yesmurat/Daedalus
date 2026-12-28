/*
The retire record: one per instruction leaving WB, written by the Verilator
harnesses' trace builds (from RVFI: sim/sim_main.cpp, bench/sim_main.cpp),
so two runs, say before and after an RTL change, can be compared record by
record.

	1. Full mode writes every record as a line.

	2. Checkpoint mode - for long runs - writes "C <records so far> <last cycle>
	   <hash>" every `every` records and at the end: the hash is 64-bit FNV-1a
	   over every record's 13 fields as little-endian 64-bit words, from the first
	   record on, so two runs match if their checkpoints do. Header-only C, so
	   a C program can write the same records.
*/
#pragma once

#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

#define RTRACE_EVERY 1000000 // records per checkpoint

struct retire {

	uint64_t cycle;     // the harness's cycle count when it left WB
	uint64_t order;     // 0, 1, 2, ... in retirement order
	uint64_t pc;
	uint64_t insn;
	uint64_t rd;        // 0 if nothing was written
	uint64_t rd_wdata;
	uint64_t mem_addr;
	uint64_t mem_rmask; // the bytes read, of the aligned doubleword
	uint64_t mem_wmask; // the bytes written
	uint64_t mem_rdata;
	uint64_t mem_wdata;
	bool     trap;      // it trapped: a bubble that only redirects
	bool     intr;      // the first instruction of an interrupt handler

};

struct rtrace {

	FILE*              f;     // NULL if it couldn't be opened: the hash is still kept
	bool               full;
	unsigned long long every;
	unsigned long long count;
	unsigned long long last_cycle;
	unsigned long long hash;

};

// False if the file can't be written
static inline bool rtrace_open(struct rtrace* t, const char* path, bool full, uint64_t every) {

	t->f          = fopen(path, "w");
	t->full       = full;
	t->every      = every;
	t->count      = 0;
	t->last_cycle = 0;
	t->hash       = 0xcbf29ce484222325ull; // FNV-1a's offset basis

	if (t->f) {
		setvbuf(t->f, NULL, _IOFBF, 1 << 20);
	}

	return t->f != NULL;

}

static inline void rtrace_checkpoint(struct rtrace* t) {

	fprintf(t->f, "C %llu %llu %016llx\n", t->count, t->last_cycle, t->hash);

}

static inline void rtrace_add(struct rtrace* t, const struct retire* r) {

	const unsigned long long w[13] = {
										r->cycle,
									   	r->order,
									   	r->pc,
									   	r->insn,
									   	r->rd,
										r->rd_wdata,
										r->mem_addr,
										r->mem_rmask,
										r->mem_wmask,
										r->mem_rdata,
										r->mem_wdata,
										r->trap,
										r->intr
									};

	for (int k = 0; k < 13; k++) {

		for (int i = 0; i < 64; i += 8)
			t->hash = (t->hash ^ ((w[k] >> i) & 0xff)) * 0x100000001b3ull;

	}

	t->count++;
	t->last_cycle = r->cycle;

	if (t->f && t->full) {
		fprintf(t->f, "%llu %llu %016llx %08llx %02llx %016llx %016llx %02llx %02llx %016llx %016llx %llu %llu\n",
				w[0], w[1], w[2], w[3], w[4], w[5], w[6], w[7], w[8], w[9], w[10], w[11], w[12]);
	}

	else if (t->f && t->count % t->every == 0) {
		rtrace_checkpoint(t);
	}

}

// The last checkpoint (unless one was just written), and the file closed;
// does nothing if already closed
static inline void rtrace_close(struct rtrace* t) {

	if (!t->f) {
		return;
	}

	if (!t->full && (t->count == 0 || t->count % t->every != 0)) {
		rtrace_checkpoint(t);
	}

	fclose(t->f);
	t->f = NULL;

}
