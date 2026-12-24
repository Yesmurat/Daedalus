/*
Verilator testbench for the chip (chip_top.sv), RTL or routed netlist: a
program (+MEM=<hex>) in the main memory off the chip, run until its verdict
shows on the pins:

	by default, a test program's result word on the AXI4 bus (1: pass, else
	which test case failed);
	with +UART, the first line on the UART starting with PASS or FAIL (the
	FreeRTOS demo).

Prints the cycle count, so RTL and netlist runs can be compared.
+MAX_CYCLES=<n> bounds the run (default 200000), +TESTNAME=<label> names
it. Exits non-zero unless the program passed.

Built with --trace-saif (make -C asic power), +SAIF=<file> records how
often every net toggles over +SAIF_CYCLES=<n> cycles from cycle
+SAIF_START=<n>, in real time at the chip's clock, for the power report;
the run ends there, its program unfinished.
*/
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <verilated.h>
#include "Vchip_top.h"
#if VM_TRACE_SAIF
#include <verilated_saif_c.h>
#endif

// From the Makefile (-D): the clock the chip is built for, which fixes its
// UART's bit time
#ifndef CLK_HZ
#error "build with -DCLK_HZ=<clock in Hz> (see the Makefile)"
#endif
static constexpr uint64_t CLKS_PER_BIT = (CLK_HZ + 115200 / 2) / 115200;

// The value of +<name>=<value>, or fallback
static std::string plusarg(VerilatedContext& contextp, const char* name, const char* fallback) {

	std::string arg = contextp.commandArgsPlusMatch(name);
	size_t prefix = strlen(name) + 1;

	return arg.size() > prefix ? arg.substr(prefix) : fallback;

}

int main(int argc, char** argv) {

	VerilatedContext contextp;
	contextp.commandArgs(argc, argv);

	const std::string testname = plusarg(contextp, "TESTNAME=", "program");
	const uint64_t max_cycles = std::strtoull(plusarg(contextp, "MAX_CYCLES=", "200000").c_str(), nullptr, 10);
	const bool uart = std::string(contextp.commandArgsPlusMatch("UART")) == "+UART";

#if VM_TRACE_SAIF
	const std::string saif_file = plusarg(contextp, "SAIF=", "");
	const uint64_t saif_start = std::strtoull(plusarg(contextp, "SAIF_START=", "0").c_str(), nullptr, 10);
	const uint64_t saif_cycles = std::strtoull(plusarg(contextp, "SAIF_CYCLES=", "0").c_str(), nullptr, 10);
	contextp.traceEverOn(true);
#endif

	Vchip_top top{&contextp};

#if VM_TRACE_SAIF
	// time in ps: half a clock period a step
	constexpr uint64_t HALF_PS = (500000000000ull + CLK_HZ / 2) / CLK_HZ;
	VerilatedSaifC saif;
	top.trace(&saif, 99);
#endif

	top.clk = 0;
	top.rst_n = 0;
	top.eval();

	std::string line;
	int passed = -1;
	uint32_t result = 0;
	bool in_frame = false;
	uint64_t frame_start = 0, cycle;
	unsigned bit_index = 0, byte = 0;
	int prev_tx = 1;

	for (cycle = 0; cycle < max_cycles && passed < 0; cycle++) {

		if (cycle == 8) {
			top.rst_n = 1;
		}

		// the result word, as the edge takes it
		top.eval();

		if (!uart && top.rst_n && top.result_valid) {
			result = top.result;
			passed = result == 1;
		}

		top.clk = 1;
		top.eval();
#if VM_TRACE_SAIF
		// time from the window's start: the file's duration counts from 0
		const uint64_t t = 2 * (cycle - saif_start) * HALF_PS;

		if (!saif_file.empty() && cycle == saif_start) {
			contextp.time(t);
			saif.open(saif_file.c_str());
		}

		if (saif.isOpen()) {
			contextp.time(t);
			saif.dump(contextp.time());
		}
#endif
		top.clk = 0;
		top.eval();
#if VM_TRACE_SAIF
		if (saif.isOpen()) {

			contextp.time(t + HALF_PS);
			saif.dump(contextp.time());

			if (cycle + 1 == saif_start + saif_cycles) {
				contextp.time(t + 2 * HALF_PS);
				saif.dump(contextp.time());
				saif.close();
				std::printf("%-12s SAIF: cycles %llu to %llu in %s\n", testname.c_str(),
					static_cast<unsigned long long>(saif_start), static_cast<unsigned long long>(cycle + 1),
					saif_file.c_str());
				top.final();
				return 0;
			}

		}
#endif

		if (!uart) {
			continue;
		}

		// UART receiver: on a falling edge from idle, sample each bit in the
		// middle of its period
		int tx = top.uart_tx_o;

		if (!in_frame) {

			if (cycle > 16 && prev_tx == 1 && tx == 0) {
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

				std::putchar(static_cast<int>(byte));
				std::fflush(stdout);
				in_frame = false;

				if (byte != '\n') {
					line += static_cast<char>(byte);
				}

				else {

					if (line.rfind("PASS", 0) == 0) {
						passed = 1;
					}

					else if (line.rfind("FAIL", 0) == 0) {
						passed = 0;
					}

					line.clear();

				}

			}

		}

		prev_tx = tx;

	}

	top.final();

	if (passed < 0) {
		std::printf("%-12s TIMEOUT (%llu cycles)\n", testname.c_str(), static_cast<unsigned long long>(cycle));
		return 1;
	}

	if (!passed && !uart) {
		std::printf("%-12s FAIL (test case %u)\n", testname.c_str(), result >> 1);
		return 1;
	}

	std::printf("%-12s %s (%llu cycles)\n", testname.c_str(), passed ? "PASS" : "FAIL",
		static_cast<unsigned long long>(cycle));

	return !passed;

}
