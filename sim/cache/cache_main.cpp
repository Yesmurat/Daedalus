/*
Randomized test of the cached memory system (memsys.sv: both
caches, the arbiter and the latency-model memory), driven the way the
core drives it (rtl/riscv.sv's memory protocol) and checked against a
plain array model of memory:

	- instruction side: every cycle an address; the next cycle, unless
	  IMemStall, the instruction there. Fetch runs mostly sequentially with
	  random jumps; while stalled it repeats the address, or sometimes
	  switches to another one, as a mispredict redirecting fetch does.
	- data side: every cycle the access in EX (a load, a store of a byte,
	  halfword, word or - at XLEN 64 - doubleword, fence.i, or nothing), taken by the cache unless it
	  stalls; the next unstalled cycle, a load's XLEN-bit word. While stalled, EX
	  holds the access behind the one being served, as the frozen pipeline
	  does - so a cache that took it would be caught.
	- code written as data: some stores go to the instructions just ahead
	  of fetch. Until the next fence.i, a fetch there may return any value
	  the word has had since the last one; after it, only the newest.
	- now and then, code rewritten just ahead: fetch jumps to a line and
	  stays there while the next one is prefetched, that next line is stored
	  to, fence.i, and fetch runs on into it.

Addresses mostly fall in a small window that wanders, with jumps
anywhere in 32 KB (instructions) or 16 KB (data), so every cache size
sees hits, misses, evictions and conflicting buffered writes.

Usage: Vmemsys +CYCLES=<n> +SEED=<n> [+MEMLAT=<n> +MEMJITTER=<n>]
*/
#include "Vmemsys.h"
#include "verilated.h"

#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <unordered_map>
#include <vector>

#ifndef XLEN
#define XLEN 32
#endif

static constexpr uint32_t XBYTES = XLEN / 8; // the data port's width
static constexpr uint32_t IBASE = 0x80000000u, IWORDS = 8192; // 32 KB
static constexpr uint32_t DBASE = 0x80010000u, DWORDS = 4096; // 16 KB
static constexpr int      HANG  = 2000; // cycles stalled before calling it a deadlock

static std::mt19937 rng;

static uint32_t rnd(uint32_t n) {

	return std::uniform_int_distribution<uint32_t>(0, n - 1)(rng);

}

// An address in a region: mostly near a window that drifts, sometimes anywhere
struct Stream {
	uint32_t base, words, window = 0;

	uint32_t pick() {

		if (rnd(100) < 2) {
			window = rnd(words);
		}

		if (rnd(100) < 80) {
			return base + 4 * ((window + rnd(64)) % words);
		}

		return base + 4 * rnd(words);

	}
};

// A data access, as EX gives it
struct Access {
	enum Kind { NONE, LOAD, STORE, FENCEI } kind;
	uint32_t addr;
	uint64_t wdata;
	uint32_t be;
	uint64_t rep; // the store's bytes in their lanes
};

// The next access; now and then one to the code just ahead of fetch (pcf)
static Access next_access(Stream& s, uint32_t pcf) {

	uint32_t addr = rnd(100) < 5 ? IBASE + 4 * (((pcf - IBASE) / 4 + rnd(32)) % IWORDS) : s.pick();
	addr &= ~(XBYTES - 1);
	Access x{Access::NONE, addr, 0, (1u << XBYTES) - 1, 0};
	uint32_t kind = rnd(1000);

	if (kind < 5) {
		x.kind = Access::FENCEI;
	}

	else if (kind < 400) {
		x.kind = Access::LOAD;
	}

	else if (kind < 700) {

		// 1, 2, 4 (or 8) bytes, at a multiple of that
		uint64_t v     = static_cast<uint64_t>(rng()) << 32 | rng();
		uint32_t bytes = 1u << rnd(XLEN == 64 ? 4 : 3);
		uint32_t lane  = rnd(XBYTES) & ~(bytes - 1);
		uint64_t keep  = bytes == 8 ? ~0ull : (1ull << (8 * bytes)) - 1;

		for (uint32_t i = 0; i < XBYTES; i += bytes)
			x.rep |= (v & keep) << (8 * i);

		x.be    = ((1u << bytes) - 1) << lane;
		x.kind  = Access::STORE;
		x.addr += lane;
		x.wdata = v;

	}

	return x;

}

static void present(Vmemsys& top, const Access& x) {

	top.DMemReadE  = x.kind == Access::LOAD;
	top.DMemFenceIE = x.kind == Access::FENCEI;
	top.DMemWriteE = x.kind == Access::STORE;
	top.DMemAddrE  = x.addr;
	top.DMemWDataE = x.wdata;
	top.DMemBEE    = x.be;

}

// The memory image: each region's words after an @ directive, counted in
// words from RAM's base (as scripts/elf2hex.py writes them)
static void write_hex(const std::string& path, const std::vector<uint32_t>& imem,
	const std::vector<uint32_t>& dmem) {

	FILE* f = std::fopen(path.c_str(), "w");

	if (!f) {
		std::perror(path.c_str());
		std::exit(2);
	}

	std::fprintf(f, "@0\n"); // instructions at the base

	for (uint32_t w : imem)
		std::fprintf(f, "%08x\n", w);

	std::fprintf(f, "@%x\n", (DBASE - IBASE) / 4);

	for (uint32_t w : dmem)
		std::fprintf(f, "%08x\n", w);

	std::fclose(f);

}

int main(int argc, char** argv) {

	uint64_t cycles = 1000000;
	uint32_t seed = 1;

	for (int i = 1; i < argc; i++) {

		if (!std::strncmp(argv[i], "+CYCLES=", 8)) {
			cycles = std::strtoull(argv[i] + 8, nullptr, 10);
		}

		if (!std::strncmp(argv[i], "+SEED=", 6)) {
			seed = std::strtoul(argv[i] + 6, nullptr, 10);
		}

	}

	rng.seed(seed);

	// Random memory contents, given to the model through its image
	std::vector<uint32_t> imem(IWORDS), dmem(DWORDS);

	for (auto& w : imem)
		w = rng();

	for (auto& w : dmem)
		w = rng();

	std::string file = "cache_mem_" + std::to_string(seed) + ".hex";
	write_hex(file, imem, dmem);

	std::vector<std::string> args(argv, argv + argc);
	args.push_back("+MEM=" + file);
	args.push_back("+verilator+seed+" + std::to_string(seed));
	std::vector<const char*> cargs;

	for (auto& a : args)
		cargs.push_back(a.c_str());

	VerilatedContext ctx;
	ctx.commandArgs(static_cast<int>(cargs.size()), cargs.data());
	Vmemsys top(&ctx);

	Stream istream{IBASE, IWORDS}, dstream{DBASE, DWORDS};

	// Reset
	top.rst = 1;
	top.IMemAddr = IBASE;
	top.DMemReadE = top.DMemWriteE = 0;

	for (int i = 0; i < 4; i++) {
		top.clk = 0; top.eval();
		top.clk = 1; top.eval();
	}

	top.clk = 0;
	top.rst = 0;
	top.eval();

	uint32_t pcf = IBASE;              // the address whose instruction is due
	bool     m_load = false;           // the access in MEM is a load...
	bool     m_fence = false;          //   or fence.i, done once MEM moves on
	uint64_t m_expect = 0;             //   expecting this word
	uint32_t m_addr = 0;
	uint64_t fetches = 0, loads = 0, stores = 0, fences = 0;
	Access   ex = next_access(dstream, pcf);  // the access in EX

	// The scripted rewrite of the line ahead: where it is, and its progress
	enum { IDLE, WAIT, STORE, FENCE, DONE } script = IDLE;
	uint32_t script_at = 0, script_wait = 0;

	// Memory, both regions
	auto word = [&](uint32_t a) -> uint32_t& {

		return a >= DBASE ? dmem[((a - DBASE) / 4) % DWORDS] : imem[((a - IBASE) / 4) % IWORDS];

	};

	// Code words written since the last fence.i, and the values they had:
	// a fetch may still see any of them
	std::unordered_map<uint32_t, std::vector<uint32_t>> stale;
	present(top, ex);
	int istalled = 0, dstalled = 0;

	for (uint64_t c = 0; c < cycles; c++) {

		top.eval(); // the outputs for this cycle, from the last edge

		// Instruction side
		uint32_t next;

		if (!top.IMemStall) {

			uint32_t i = ((pcf - IBASE) / 4) % IWORDS;
			uint32_t want = imem[i];
			auto old = stale.find(i);
			bool ok = top.RD_instr == want || (old != stale.end()
				&& std::find(old->second.begin(), old->second.end(), top.RD_instr) != old->second.end());

			if (!ok) {
				std::printf("FAIL: cycle %llu: fetch at %08x gave %08x, expected %08x%s\n",
					(unsigned long long)c, pcf, top.RD_instr, want,
					old != stale.end() ? " or a value from before the last store" : "");
				return 1;
			}

			fetches++;
			istalled = 0;
			next = rnd(100) < 85 ? IBASE + (pcf - IBASE + 4) % (4 * IWORDS) : istream.pick();

			if (script == IDLE && rnd(3000) == 0) {

				script      = WAIT;
				script_at   = IBASE + 64 * rnd(IWORDS / 16 - 2); // a line, any size
				script_wait = 80;

			}

			if (script == WAIT || script == STORE || script == FENCE) {
				next = script_at; // stay: the next line gets prefetched
			}

			else if (script == DONE) {

				next = IBASE + (pcf - IBASE + 4) % (4 * IWORDS); // run on into it

				if (next >= script_at + 64) {
					script = IDLE;
				}

			}

		}

		else {

			// not counted while a fence.i's write-backs hold the bus (the data
			// side's limit catches a flush that never ends)
			istalled = m_fence ? 0 : istalled + 1;

			if (istalled > HANG) {
				std::printf("FAIL: cycle %llu: fetch stalled %d cycles\n", (unsigned long long)c, HANG);
				return 1;
			}

			next = rnd(100) < 5 && script == IDLE ? istream.pick() : pcf; // a redirect, or hold

		}

		top.IMemAddr = next;
		pcf = next;

		// Data side: the access in EX is taken this cycle unless stalling
		if (!top.DMemStall) {

			if (m_load) {

				if (top.RD_data != m_expect) {
					std::printf("FAIL: cycle %llu: load at %08x gave %llx, expected %llx\n",
						(unsigned long long)c, m_addr, (unsigned long long)top.RD_data, (unsigned long long)m_expect);
					return 1;
				}

				loads++;

			}

			// fence.i, done: from now on, fetches see the newest code (what was
			// fetched while it worked is refetched in the pipeline)
			if (m_fence) {
				stale.clear();
				fences++;
			}

			dstalled = 0;
			// EX's access is taken: it moves to MEM, and memory changes now
			uint32_t aligned = ex.addr & ~(XBYTES - 1);
			m_load  = ex.kind == Access::LOAD;
			m_fence = ex.kind == Access::FENCEI;
			m_addr  = ex.addr;

			if (m_load) {

				m_expect = 0;

				for (uint32_t i = 0; i < XBYTES; i += 4)
					m_expect |= static_cast<uint64_t>(word(aligned + i)) << (8 * i);

			}

			if (ex.kind == Access::STORE) {

				for (uint32_t i = 0; i < XBYTES; i += 4) {

					if (!(ex.be >> i & 0xf)) {
						continue;
					}

					uint32_t& w = word(aligned + i);

					if (aligned < DBASE) {
						stale[((aligned + i - IBASE) / 4) % IWORDS].push_back(w);
					}

					for (int b = 0; b < 4; b++) {

						if (ex.be >> (i + b) & 1) {
							w = (w & ~(0xffu << 8 * b)) | (static_cast<uint32_t>(ex.rep >> (8 * i)) & (0xffu << 8 * b));
						}

					}

				}

				stores++;

			}

			present(top, ex);
			ex = next_access(dstream, pcf); // what EX will hold next

			if (script == WAIT && script_wait-- == 0) {

				// a word of the line after, in any line size
				uint32_t a = script_at + (rnd(2) ? 16 : 32) + 4 * rnd(4);
				uint64_t v = static_cast<uint64_t>(rng()) << 32 | rng();
				ex = Access{Access::STORE, a & ~(XBYTES - 1), v, (1u << XBYTES) - 1, v};

				if (XLEN == 32) {
					ex.rep = static_cast<uint32_t>(v);
				}

				script = STORE;

			}

			else if (script == STORE) {
				ex     = Access{Access::FENCEI, 0x80010000u, 0, (1u << XBYTES) - 1, 0};
				script = FENCE;
			}

			else if (script == FENCE && m_fence) {
				script = DONE; // the fence.i is in MEM; fetch moves on after it
			}

		}

		else {

			// fence.i may write back every line of the cache
			int limit = m_fence ? 100 * HANG : HANG;

			if (++dstalled > limit) {
				std::printf("FAIL: cycle %llu: data stalled %d cycles\n", (unsigned long long)c, limit);
				return 1;
			}

			present(top, ex); // not taken; still in EX

		}

		top.eval();
		top.clk = 1; top.eval();
		top.clk = 0;

	}

	std::remove(file.c_str());
	std::printf("PASS: %llu fetches, %llu loads, %llu stores, %llu fence.i checked\n",
		(unsigned long long)fetches, (unsigned long long)loads, (unsigned long long)stores,
		(unsigned long long)fences);
	return 0;

}
