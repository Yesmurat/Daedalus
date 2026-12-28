/*
Verilator testbench: a program on the SoC (soc/soc.sv or cached_soc.sv,
configured by bench/Makefile), wrapped in bench_top.sv for its cycle
counters. The program is loaded at run time: +MEM=<hex>.

Holds reset for a few cycles, then plays the host on the UART: decodes the
TX line (8N1) and prints what arrives. Stops at the first line starting
with PASS or FAIL - or, for CoreMark (upstream's code, unmodified), its
verdict line - then breaks the run's cycles down by where they went. For
CoreMark it also works out the score from the tick (= clock cycle) and
iteration counts it printed: exactly, where CoreMark itself (built
without floating point) only prints whole iterations per second.

Exits non-zero unless the program passed. +MAX_SECONDS=<s> (simulated,
default 60) bounds the run.

+BTRACE=<file> writes each branch and jump on the right path, "<pc>
<target> <taken>" in hex, for bench/studies/bpred_study.cpp; +BTRACE_MAX=<n>
stops after n. +DTRACE=<file> likewise each load and store, "<pc> <address>
<is a load>", for bench/studies/dpref_study.cpp. +ITRACE=<file> writes every
instruction on the right path, "<pc> <redirects>", for
bench/studies/pipe_study.cpp.

In the trace build (make rvfi, -DRVFI_TRACE), +RTRACE=<file> writes a
retire record per instruction from RVFI, and +RTRACE_CKPT=<file> only their
checkpoints (sim/rtrace.h), so two runs can be compared instruction by
instruction.
*/
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <verilated.h>
#include "Vbench_top.h"

#ifdef RVFI_TRACE
#include "Vbench_top___024root.h"
#include "../sim/rtrace.h"
#define RVFI(x) top.rootp->bench_top__DOT__sys__DOT__u_soc__DOT__core__DOT__rvfi_##x
#endif

// From the Makefile (-D): the clock rate the SoC is built for, and its baud.
#ifndef CLK_HZ
#error "build with -DCLK_HZ=<clock in Hz> (see the Makefile)"
#endif
#ifndef BAUD
#error "build with -DBAUD=<baud rate> (see the Makefile)"
#endif

static constexpr uint64_t CLKS_PER_BIT = (CLK_HZ + BAUD / 2) / BAUD;

// The value after "<label> : " on a line of CoreMark's output, or -1.
static long long field(const std::string& out, const char* label) {

	size_t at = out.find(label);

	if (at == std::string::npos) {
		return -1;
	}

	at = out.find(':', at);

	if (at == std::string::npos) {
		return -1;
	}

	return std::strtoll(out.c_str() + at + 1, nullptr, 10);

}

// The verdict of the line just completed at the end of out: 1 pass, 0 fail,
// -1 none.
static int verdict(const std::string& out) {

	size_t start = out.rfind('\n', out.size() - 2);
	std::string line = out.substr(start == std::string::npos ? 0 : start + 1);

	if (line.rfind("PASS", 0) == 0 || line.find("Correct operation validated") != std::string::npos) {
		return 1;
	}

	if (line.rfind("FAIL", 0) == 0 || line.find("Errors detected") != std::string::npos ||
		line.find("Cannot validate") != std::string::npos) {
		return 0;
	}

	return -1;

}

int main(int argc, char** argv) {

	VerilatedContext contextp;
	contextp.commandArgs(argc, argv);

	if (std::string(contextp.commandArgsPlusMatch("MEM=")).size() <= strlen("+MEM=")) {
		std::printf("FAIL: no program: give +MEM=<hex file> (see bench/Makefile)\n");
		return 1;
	}

	double max_seconds = 60;
	std::string arg = contextp.commandArgsPlusMatch("MAX_SECONDS=");

	if (arg.size() > strlen("+MAX_SECONDS=")) {
		max_seconds = atof(arg.c_str() + strlen("+MAX_SECONDS="));
	}

	const uint64_t max_cycles = static_cast<uint64_t>(max_seconds * CLK_HZ);

	Vbench_top top{&contextp};

	FILE*    btrace     = nullptr;
	uint64_t btrace_max = ~0ull;
	std::string trace_arg = contextp.commandArgsPlusMatch("BTRACE=");

	if (trace_arg.size() > strlen("+BTRACE=")) {
		btrace = std::fopen(trace_arg.c_str() + strlen("+BTRACE="), "w");
	}

	FILE* dtrace = nullptr;
	trace_arg    = contextp.commandArgsPlusMatch("DTRACE=");

	if (trace_arg.size() > strlen("+DTRACE=")) {
		dtrace = std::fopen(trace_arg.c_str() + strlen("+DTRACE="), "w");
	}

	FILE* itrace = nullptr;
	trace_arg    = contextp.commandArgsPlusMatch("ITRACE=");

	if (trace_arg.size() > strlen("+ITRACE=")) {
		itrace = std::fopen(trace_arg.c_str() + strlen("+ITRACE="), "w");
	}

	trace_arg = contextp.commandArgsPlusMatch("BTRACE_MAX=");

	if (trace_arg.size() > strlen("+BTRACE_MAX=")) {
		btrace_max = strtoull(trace_arg.c_str() + strlen("+BTRACE_MAX="), nullptr, 10);
	}

#ifdef RVFI_TRACE
	struct rtrace rtrace = {};

	for (const char* name : { "RTRACE=", "RTRACE_CKPT=" }) {

		std::string plusarg = contextp.commandArgsPlusMatch(name);

		if (plusarg.size() > strlen(name) + 1) {

			const char* file = plusarg.c_str() + strlen(name) + 1;

			rtrace_close(&rtrace); // if both are given, the last one wins

			if (!rtrace_open(&rtrace, file, std::strcmp(name, "RTRACE=") == 0, RTRACE_EVERY)) {
				std::printf("FAIL: can't write %s\n", file);
				return 1;
			}

		}

	}
#endif

	top.clk = 0;
	top.rst = 1;
	top.eval();

	std::string out;  // everything received
	int passed = -1;
	bool in_frame = false, done = false;
	uint64_t frame_start = 0, cycle;
	unsigned bit_index = 0, byte = 0;
	int prev_tx = 1;

	for (cycle = 0; cycle < max_cycles && !done; cycle++) {

		if (cycle == 8) {
			top.rst = 0;
		}

		top.clk = 1;
		top.eval();

#ifdef RVFI_TRACE
		if (rtrace.f && RVFI(valid)) {
			const retire r = { cycle, RVFI(order), RVFI(pc_rdata), RVFI(insn), RVFI(rd_addr), RVFI(rd_wdata),
				RVFI(mem_addr), RVFI(mem_rmask), RVFI(mem_wmask), RVFI(mem_rdata), RVFI(mem_wdata),
				RVFI(trap) != 0, RVFI(intr) != 0 };
			rtrace_add(&rtrace, &r);
		}
#endif

		top.clk = 0;
		top.eval();

		// what's in EX now leaves it at the next edge
		if (btrace && !top.rst && top.bt_valid && btrace_max) {
			std::fprintf(btrace, "%llx %llx %d\n", static_cast<unsigned long long>(top.bt_pc),
				static_cast<unsigned long long>(top.bt_target), top.bt_taken);
			btrace_max--;
		}

		if (dtrace && !top.rst && top.dt_valid && btrace_max) {
			std::fprintf(dtrace, "%llx %llx %d\n", static_cast<unsigned long long>(top.dt_pc),
				static_cast<unsigned long long>(top.dt_addr), top.dt_load);
			btrace_max--;
		}

		if (itrace && !top.rst && top.it_valid) {
			std::fprintf(itrace, "%llx %d\n", static_cast<unsigned long long>(top.it_pc), top.it_redirect);
		}

		// UART receiver: on a falling edge from idle, sample each bit in the
		// middle of its period.
		int tx = top.uart_tx_o;

		if (!in_frame) {

			if (prev_tx == 1 && tx == 0) {
				in_frame = true;
				frame_start = cycle;
				bit_index = 0;
				byte = 0;
			}

		}

		else if (cycle == frame_start + CLKS_PER_BIT * (2 * bit_index + 3) / 2) {

			if (bit_index < 8) {
				byte |= static_cast<unsigned>(tx) << bit_index++;
			}

			else {

				if (tx != 1) {
					std::printf("[uart] framing error (no stop bit)\n");
				}

				out += static_cast<char>(byte);
				std::putchar(static_cast<int>(byte));
				std::fflush(stdout);
				in_frame = false;

				if (byte == '\n' && (passed = verdict(out)) >= 0) {
					done = true;
				}

			}

		}

		prev_tx = tx;

	}

	top.final();

#ifdef RVFI_TRACE
	rtrace_close(&rtrace); // the last checkpoint written
#endif

	if (btrace) {
		std::fclose(btrace);
	}

	if (itrace) {
		std::fclose(itrace);
	}

	if (dtrace) {
		std::fclose(dtrace);
	}

	if (!done) {
		std::printf("\nFAIL: no PASS or FAIL line within %.0f s (%llu cycles)\n", max_seconds,
			static_cast<unsigned long long>(cycle));
		return 1;
	}

	bool valid = passed == 1;

	// CoreMark: its score
	if (out.find("CoreMark Size") != std::string::npos) {

		long long ticks = field(out, "Total ticks");
		long long iterations = field(out, "Iterations       ");

		if (ticks <= 0 || iterations <= 0) {
			std::printf("\nFAIL: couldn't read CoreMark's tick and iteration counts\n");
			return 1;
		}

		const double per_mhz = static_cast<double>(iterations) * 1e6 / static_cast<double>(ticks);
		std::printf("\n%s: %lld iterations in %lld cycles\n", valid ? "PASS" : "FAIL", iterations, ticks);
		std::printf("CoreMark/MHz: %.3f\n", per_mhz);

	}

	// Where the cycles went, over the whole run (for CoreMark: its own timing
	// runs, plus a little start-up and printing).
	const double total = static_cast<double>(top.cycles);
	const uint64_t taken = top.br_fwd_taken + top.br_bwd_taken;
	const uint64_t branches = taken + top.br_fwd_not + top.br_bwd_not;
	const uint64_t lost_redirect = 3 * (top.mispredicts + top.jalr_count + top.trap_redirects);
	const uint64_t mem_stalls = top.icache_bubbles + top.dcache_load_stalls + top.dcache_store_stalls + top.io_stalls;
	const uint64_t instructions = top.cycles - lost_redirect - top.load_use_stalls - top.div_stalls - mem_stalls;
	auto pct = [&](uint64_t n) { return 100.0 * static_cast<double>(n) / total; };

	auto row = [&](const char* what, uint64_t n) {

		std::printf("  %-34s %12llu  %5.1f%%\n", what, static_cast<unsigned long long>(n), pct(n));

	};

	std::printf("\nCycles, whole run:                   %12llu\n", static_cast<unsigned long long>(top.cycles));
	row("instructions (1 cycle each)", instructions);
	row("mispredicted branches: 3 cycles each", 3 * top.mispredicts);
	row("jalr mispredicted: 3 cycles each", 3 * top.jalr_count);

	if (top.trap_redirects) {
		row("traps, interrupts, mret: 3 cycles each", 3 * top.trap_redirects);
	}

	row("load-use stalls: 1 cycle each", top.load_use_stalls);
	row("  of them waiting on a multiply", top.mul_use_stalls);
	row("multiplies and divides: stalls", top.div_stalls);

	if (mem_stalls) { // with caches

		row("instruction-cache misses", top.icache_bubbles);
		row("data-cache misses", top.dcache_load_stalls);

		if (top.dcache_store_stalls) {
			row("write buffer full", top.dcache_store_stalls);
		}

		row("I/O accesses (AXI4-Lite)", top.io_stalls);

	}

	std::printf("CPI: %.3f\n", total / static_cast<double>(instructions));

	if (mem_stalls) {
		std::printf("Per 1000 instructions: %.2f instruction-cache misses, %.2f data-cache misses, "
			"%.2f dirty lines written back\n",
			1000.0 * top.icache_misses / instructions, 1000.0 * top.dcache_misses / instructions,
			1000.0 * top.dcache_writebacks / instructions);
	}

	std::printf("Branches: %llu, %.1f%% taken, %.1f%% predicted right - forward %llu taken / %llu not, "
		"backward %llu taken / %llu not\n",
		static_cast<unsigned long long>(branches), 100.0 * taken / branches,
		100.0 - 100.0 * top.mispredicts / branches,
		static_cast<unsigned long long>(top.br_fwd_taken), static_cast<unsigned long long>(top.br_fwd_not),
		static_cast<unsigned long long>(top.br_bwd_taken), static_cast<unsigned long long>(top.br_bwd_not));

	if (top.redirects != top.mispredicts + top.jalr_count) {
		std::printf("FAIL: counted %llu redirects, but %llu mispredicts + jalr\n",
			static_cast<unsigned long long>(top.redirects),
			static_cast<unsigned long long>(top.mispredicts + top.jalr_count));
		return 1;
	}

	return valid ? 0 : 1;

}
