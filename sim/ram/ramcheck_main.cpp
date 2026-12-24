/*
Random writes and reads on a generated RAM's netlist and on cache_ram's
model, compared after every edge: the model must be the RAM, read after
write included (a read the edge after a write to its word).

Usage: Vramcheck_tb [+CYCLES=<n>] [+SEED=<n>]
*/
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <verilated.h>
#include "Vramcheck_tb.h"

int main(int argc, char** argv) {

	VerilatedContext ctx;
	ctx.commandArgs(argc, argv);

	long     cycles = 200000;
	unsigned seed   = 1;
	std::string a   = ctx.commandArgsPlusMatch("CYCLES=");

	if (a.size() > strlen("+CYCLES=")) {
		cycles = atol(a.c_str() + strlen("+CYCLES="));
	}

	a = ctx.commandArgsPlusMatch("SEED=");

	if (a.size() > strlen("+SEED=")) {
		seed = atol(a.c_str() + strlen("+SEED="));
	}

	Vramcheck_tb top{&ctx};
	std::mt19937 rng(seed);
	const unsigned words = WORDS, groups = BITS / MASK, words32 = (BITS + 31) / 32;

	auto words_of = [&](auto& v, unsigned i) -> uint32_t& { return reinterpret_cast<uint32_t*>(&v)[i]; };
	long errors = 0, checked = 0, same_word = 0;
	unsigned last_w = ~0u;
	bool last_we = false;

	top.clk = 0;
	top.eval();

	// fill every word first, so nothing is read before it's written
	for (long c = 0; c < cycles + words; c++) {

		bool init = c < (long)words;
		unsigned aw = init ? c : rng() % words;
		// half the time read the word just written
		unsigned ar = (!init && last_we && rng() % 2) ? last_w : rng() % words;

		top.addr_w = aw;
		top.addr_r = ar;
		top.we     = init ? (1u << groups) - 1 : rng() % (1u << groups);

		if constexpr (BITS <= 32) {
			top.wdata = rng() & (BITS == 32 ? ~0u : (1u << BITS) - 1);
		}

		else if constexpr (BITS <= 64) {
			// only the port's bits: Verilator doesn't mask an input
			top.wdata = ((uint64_t)rng() << 32 | rng()) & (BITS == 64 ? ~0ull : (1ull << BITS) - 1);
		}

		else {

			for (unsigned i = 0; i < words32; i++)
				words_of(top.wdata, i) = rng();

		}

		if (!init && ar == last_w && last_we) {
			same_word++;
		}

		last_w  = aw;
		last_we = top.we != 0;

		top.eval();
		top.clk = 1;
		top.eval();
		top.clk = 0;
		top.eval();

		if (c >= (long)words) {

			checked++;

			if (std::memcmp(&top.q_netlist, &top.q_model, (BITS + 7) / 8) != 0) {

				if (errors++ < 5) {
					std::printf("FAIL: cycle %ld, read %u: netlist and model differ\n", c, ar);
				}

			}

		}

	}

	top.final();
	std::printf("%s: %s, %ld reads compared (%ld of the word written the edge before), seed %u\n",
		errors ? "FAIL" : "PASS", RAM_NAME, checked, same_word, seed);
	return errors ? 1 : 0;

}
