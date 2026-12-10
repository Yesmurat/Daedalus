/*
Random-operand test of the M extension's arithmetic: the multiplier and
divider (rtl/common/) against a C++ model of the ISA's definitions, at
XLEN 32 or 64 (with the W forms).

riscv-formal checks the pipeline around these units with stand-in
functions (ALTOPS) - it can't reason about multiplication and division in
practice - so the arithmetic itself is checked here and by the
riscv-tests/riscv-arch-test M suites: every pairing of a set of edge
values, then random operands. Both units are frozen at random, as by a
data-memory stall, and each must take exactly its latency besides.

Usage: Vmdu_tb [+RANDOM=<count>] [+SEED=<n>]
*/
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <vector>
#include <verilated.h>
#include "Vmdu_tb.h"

#ifndef XLEN
#define XLEN 32
#endif

typedef __int128          s128;
typedef unsigned __int128 u128;

static constexpr uint64_t MASK = XLEN == 64 ? ~0ull : 0xffffffffull;

static const char* MUL_NAME[4] = {"mul", "mulh", "mulhsu", "mulhu"};
static const char* DIV_NAME[4] = {"div", "divu", "rem", "remu"};

// The low `bits` of x, as a signed or an unsigned number
static s128 as_signed(uint64_t x, int bits) {

	return static_cast<s128>(static_cast<int64_t>(x << (64 - bits)) >> (64 - bits));

}

static s128 as_unsigned(uint64_t x, int bits) {

	return static_cast<s128>(x << (64 - bits) >> (64 - bits));

}

// The ISA's definitions (RISC-V unprivileged spec, "M" chapter). A W form
// takes the low words and sign-extends its 32-bit result.
static uint64_t ref_mul(int op, bool word, uint64_t a, uint64_t b) {

	if (word) {
		return static_cast<uint64_t>(as_signed(a * b, 32)) & MASK;
	}

	s128 x = (op == 1 || op == 2) ? as_signed(a, XLEN) : as_unsigned(a, XLEN);
	s128 y = (op == 1) ? as_signed(b, XLEN) : as_unsigned(b, XLEN);
	u128 p = static_cast<u128>(x) * static_cast<u128>(y);

	return static_cast<uint64_t>(op == 0 ? p : p >> XLEN) & MASK;

}

static uint64_t ref_div(int op, bool word, uint64_t a, uint64_t b) {

	int  bits      = word ? 32 : XLEN;
	bool is_signed = !(op & 1), want_rem = op >> 1;
	s128 x         = is_signed ? as_signed(a, bits) : as_unsigned(a, bits);
	s128 y         = is_signed ? as_signed(b, bits) : as_unsigned(b, bits);

	// 128 bits are wide enough that the most negative number / -1 is exact;
	// cutting back to `bits` gives the ISA's answer for it
	s128 r = y == 0 ? (want_rem ? x : -1) : (want_rem ? x % y : x / y);

	return static_cast<uint64_t>(as_signed(static_cast<uint64_t>(r), bits)) & MASK;

}

int main(int argc, char** argv) {

	VerilatedContext contextp;
	contextp.commandArgs(argc, argv);

	long random_count = 200000;
	std::string arg = contextp.commandArgsPlusMatch("RANDOM=");

	if (arg.size() > strlen("+RANDOM=")) {
		random_count = atol(arg.c_str() + strlen("+RANDOM="));
	}

	unsigned seed = 1;
	arg = contextp.commandArgsPlusMatch("SEED=");

	if (arg.size() > strlen("+SEED=")) {
		seed = static_cast<unsigned>(atol(arg.c_str() + strlen("+SEED=")));
	}

	Vmdu_tb      top{&contextp};
	std::mt19937 rng(seed);
	std::mt19937 stall(seed + 1);

	auto tick = [&] {

		top.clk = 1;
		top.eval();
		top.clk = 0;
		top.eval();

	};

	top.clk       = 0;
	top.rst       = 1;
	top.hold      = 0;
	top.mul_start = 0;
	top.div_start = 0;
	tick();
	top.rst = 0;

	long mul_checked = 0, div_checked = 0, errors = 0;

	auto fail = [&](const char* name, bool word, uint64_t a, uint64_t b, uint64_t got, uint64_t want) {

		if (errors++ < 10) {
			std::printf("FAIL: %s%s 0x%llx, 0x%llx = 0x%llx, expected 0x%llx\n", name, word ? "w" : "",
				(unsigned long long) a, (unsigned long long) b, (unsigned long long) got, (unsigned long long) want);
		}

	};

	// A unit's instruction in EX: start held, operands stable, until a
	// cycle that is neither busy nor frozen ends. The multiplier stands
	// still while frozen, so its latency counts unfrozen cycles. The divider
	// steps on and waits only at its end: it takes `latency` cycles, plus
	// any frozen from there on.
	auto run = [&](bool is_div, int latency) {

		int cycles = 0;

		while (cycles <= 200) {

			top.hold = stall() % 8 == 0;
			top.eval();
			bool busy = is_div ? top.div_busy : top.mul_busy;
			bool held = top.hold;
			tick();

			if (held && (!is_div || cycles + 1 >= latency)) {

				if (is_div) {
					latency++;
					cycles++;
				}

				continue;

			}

			cycles++;

			if (!busy && !held) {
				break;
			}

		}

		return cycles - latency;

	};

	auto check_latency = [&](const char* name, bool word, int excess) {

		if (excess != 0 && errors++ < 10) {
			std::printf("FAIL: %s%s took %+d cycles in EX\n", name, word ? "w" : "", excess);
		}

	};

	auto check_mul = [&](int op, bool word, uint64_t a, uint64_t b) {

		top.mul_a     = a;
		top.mul_b     = b;
		top.mul_op    = op;
		top.mul_word  = word;
		top.mul_start = 1;
		int excess    = run(false, XLEN == 64 ? 2 : 1);
		top.mul_start = 0;
		top.eval();
		uint64_t want = ref_mul(op, word, a, b);

		if (top.mul_result != want) {
			fail(MUL_NAME[op], word, a, b, top.mul_result, want);
		}

		check_latency(MUL_NAME[op], word, excess);
		mul_checked++;

	};

	auto check_div = [&](int op, bool word, uint64_t a, uint64_t b) {

		top.div_a     = a;
		top.div_b     = b;
		top.div_op    = op;
		top.div_word  = word;
		top.div_start = 1;
		int excess    = run(true, (word ? 32 : XLEN) + 2);
		top.div_start = 0;
		top.hold      = 0;
		top.eval();
		tick(); // between divides: back to idle
		uint64_t want = ref_div(op, word, a, b);

		if (top.div_result != want) {
			fail(DIV_NAME[op], word, a, b, top.div_result, want);
		}

		check_latency(DIV_NAME[op], word, excess);
		div_checked++;

	};

	// Both, in every form: the W forms are mulw (op 0) and all four divides
	auto check = [&](int op, uint64_t a, uint64_t b, bool divide) {

		check_mul(op, false, a, b);

		if (XLEN == 64 && op == 0) {
			check_mul(op, true, a, b);
		}

		if (divide) {

			check_div(op, false, a, b);

			if (XLEN == 64) {
				check_div(op, true, a, b);
			}

		}

	};

	// Every pairing of the edge values, for every operation.
	const uint64_t edge32[] = {0x00000000, 0x00000001, 0x00000002, 0x00000003, 0x7fffffff,
		0x80000000, 0x80000001, 0xfffffffe, 0xffffffff, 0x0000ffff,
		0x00010000, 0xffff0000, 0x0000fffe, 0x00008000, 0xffff8000,
		0x55555555, 0xaaaaaaaa, 0x12345678, 0xedcba988};
	std::vector<uint64_t> edge(std::begin(edge32), std::end(edge32));

	if (XLEN == 64) {

		for (uint64_t x : {0x0000000100000000ull, 0x00000000ffffffffull, 0x7fffffffffffffffull,
				0x8000000000000000ull, 0x8000000000000001ull, 0xfffffffffffffffeull, 0xffffffffffffffffull,
				0xffffffff80000000ull, 0x0000ffff0000ffffull, 0x5555555555555555ull, 0x123456789abcdef0ull})
			edge.push_back(x);

	}

	for (uint64_t a : edge)
		for (uint64_t b : edge)
			for (int op = 0; op < 4; op++)
				check(op, a, b, true);

	// Random operands - including small and sign-extended ones, so divides
	// also see quotients of every size, not just 0 and 1.
	auto operand = [&] {

		uint64_t x = (static_cast<uint64_t>(rng()) << 32 | rng()) & MASK;

		switch (rng() % 4) {

			case 0: {

				return x; // full width

			}

			case 1: {

				return x >> (rng() % XLEN); // small positive

			}

			case 2: {

				return -(x >> (rng() % XLEN)) & MASK; // small negative

			}

			default: {

				return x & 0xffff; // 16-bit

			}

		}

	};

	for (long i = 0; i < random_count; i++) {

		int      op = rng() % 4;
		uint64_t a  = operand(), b = operand();
		check(op, a, b, i % 10 == 0); // divides take far longer

	}

	top.final();
	std::printf("%s: XLEN %d, %ld multiplies, %ld divides checked (seed %u)\n", errors ? "FAIL" : "PASS",
		XLEN, mul_checked, div_checked, seed);
	return errors ? 1 : 0;

}
