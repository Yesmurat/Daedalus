/*
Verilator harness for the RV64IM core.

Runs the design against whatever program is loaded via +MEM= and
watches the data-memory write bus for a store to SIGNATURE_ADDR. Test
programs (see tests/) write a signature word there using the same encoding
as upstream riscv-tests: value 1 means every check passed, and an odd value
(testnum << 1) | 1 means TEST_CASE number `testnum` failed. A run that
stores neither and burns through MAX_CYCLES is reported as a timeout, which
usually means the core hung (e.g. stuck in a branch/jump loop it shouldn't
have taken).

Set SIM_VCD=<path> to additionally dump a waveform for the run.

Set SIM_TRACE=<path> to additionally dump a per-instruction commit trace
(one line per register writeback: "<pc> <rd> <value>", all hex, no
prefixes) for comparison against a golden model - see scripts/spike_diff.py.

Set SIM_SIG=<path> (with +SIG_START=/+SIG_END= plusargs) to run in
riscv-arch-test mode instead: shadows every data-memory write within the
program's span (see tests/env/arch_test_link.ld), and on seeing
RVMODEL_HALT's store to HALT_ADDR (tests/env/model_test.h) dumps
[SIG_START, SIG_END) to SIM_SIG as one 32-bit hex word per line - the same
format Spike's own `+signature=`/`+signature-granularity=4` produces, for
scripts/arch_test_diff.py to compare against.

In the trace build (make rvfi, -DRVFI_TRACE), +RTRACE=<file> writes a
retire record per instruction from RVFI, and +RTRACE_CKPT=<file> only their
checkpoints (rtrace.h), so two runs can be compared instruction by
instruction.
*/
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vtop.h"

#ifdef RVFI_TRACE
#include "Vtop___024root.h"
#include "rtrace.h"
#define RVFI(x) top.rootp->top__DOT__riscv__DOT__rvfi_##x
#endif

#ifndef XLEN
#define XLEN 64 // the netlist builds
#endif

static constexpr int XBYTES = XLEN / 8; // the data port's width

static constexpr uint32_t SIGNATURE_ADDR = 0x80002ffc;
static constexpr uint32_t HALT_ADDR      = 0x8000fffc;
static constexpr uint32_t ARCHTEST_MEM_BASE = 0x80000000;
static constexpr uint32_t ARCHTEST_MEM_SIZE = 0x10000; // covers code (32K) and data (8K), see arch_test_link.ld
static constexpr vluint64_t MAX_CYCLES = 200000; // default; +MAX_CYCLES=<n> overrides

static uint32_t parse_plusarg_hex(VerilatedContext& contextp, const char* prefix) {

	std::string arg = contextp.commandArgsPlusMatch(prefix);
	size_t prefix_len = strlen(prefix) + 1; // +1 for the leading '+'

	if (arg.size() <= prefix_len) {
		return 0;
	}

	return strtoul(arg.c_str() + prefix_len, nullptr, 16);

}

// Mirrors what rtl/memory/ram.sv's own $readmemh call loads, so the
// shadow starts from the same initial content (static .data, e.g. arch-test's
// canary words) instead of just zero - only runtime stores get observed on
// the MemWriteM bus, so without this any statically-initialized word would
// silently read back as 0 in the dumped signature. The image's @ directives
// count words from RAM's base (scripts/elf2hex.py), where mem starts too.
static void load_hex(const char* path, std::vector<uint8_t>& mem) {

	FILE* f = std::fopen(path, "r");

	if (!f) {
		return;
	}

	char line[256];
	uint32_t word_idx = 0;

	while (std::fgets(line, sizeof(line), f)) {

		size_t len = strlen(line);

		while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r'))
			line[--len] = '\0';

		if (len == 0) {
			continue;
		}

		if (line[0] == '@') {
			word_idx = strtoul(line + 1, nullptr, 16);
			continue;
		}

		uint32_t word = strtoul(line, nullptr, 16);
		uint32_t off = word_idx * 4;

		if (off + 4 <= mem.size()) {
			mem[off]     = word & 0xff;
			mem[off + 1] = (word >> 8) & 0xff;
			mem[off + 2] = (word >> 16) & 0xff;
			mem[off + 3] = (word >> 24) & 0xff;
		}

		word_idx++;

	}

	std::fclose(f);

}

int main(int argc, char** argv) {

	VerilatedContext contextp;
	contextp.commandArgs(argc, argv);

	// Optional +TESTNAME=<label>, purely cosmetic for the runner's output.
	const char* testname = "test";
	std::string testname_arg = contextp.commandArgsPlusMatch("TESTNAME=");

	if (testname_arg.size() > strlen("+TESTNAME=")) {
		testname = testname_arg.c_str() + strlen("+TESTNAME=");
	}

	Vtop top{&contextp};

	VerilatedVcdC* tfp = nullptr;
	vluint64_t vcd_time = 0;

	if (const char* vcd_path = getenv("SIM_VCD")) {
		contextp.traceEverOn(true);
		tfp = new VerilatedVcdC;
		top.trace(tfp, 99);
		tfp->open(vcd_path);
	}

	FILE* trace_fp = nullptr;

	if (const char* trace_path = getenv("SIM_TRACE")) {
		trace_fp = std::fopen(trace_path, "w");
	}

#ifdef RVFI_TRACE
	struct rtrace rtrace = {};

	for (const char* arg : { "RTRACE=", "RTRACE_CKPT=" }) {

		std::string plusarg = contextp.commandArgsPlusMatch(arg);

		if (plusarg.size() > strlen(arg) + 1) {

			const char* file = plusarg.c_str() + strlen(arg) + 1;

			rtrace_close(&rtrace); // if both are given, the last one wins

			if (!rtrace_open(&rtrace, file, std::strcmp(arg, "RTRACE=") == 0, RTRACE_EVERY)) {
				std::fprintf(stderr, "can't write %s\n", file);
				return 2;
			}

		}

	}
#endif

	const char* sig_path = getenv("SIM_SIG");
	std::vector<uint8_t> archtest_mem;
	uint32_t sig_start = 0, sig_end = 0;

	if (sig_path) {
		archtest_mem.assign(ARCHTEST_MEM_SIZE, 0);
		sig_start = parse_plusarg_hex(contextp, "SIG_START=");
		sig_end   = parse_plusarg_hex(contextp, "SIG_END=");

		std::string mem_arg = contextp.commandArgsPlusMatch("MEM=");
		const char* mem_path = mem_arg.size() > strlen("+MEM=")
			? mem_arg.c_str() + strlen("+MEM=")
			: "mem.hex";
		load_hex(mem_path, archtest_mem);
	}

	top.clk = 0;
	top.clr = 1;
	top.eval();

	if (tfp) {
		tfp->dump(vcd_time++);
	}

	bool signature_seen = false;
	uint32_t signature_value = 0;
	bool halted = false;
	vluint64_t cycles = 0;

	vluint64_t max_cycles = MAX_CYCLES;

	{

		std::string arg = contextp.commandArgsPlusMatch("MAX_CYCLES=");

		if (arg.size() > strlen("+MAX_CYCLES=")) {
			max_cycles = strtoull(arg.c_str() + strlen("+MAX_CYCLES="), nullptr, 10);
		}

	}

	for (; cycles < max_cycles && !signature_seen && !halted; cycles++) {

		// De-assert reset a couple of clock edges in, matching the original
		// Questa testbench's `clr <= 1; #2; clr <= 0;` sequencing.
		if (cycles == 2) {
			top.clr = 0;
		}

		top.clk = 0;
		top.eval();

		if (tfp) {
			tfp->dump(vcd_time++);
		}

		top.clk = 1;
		top.eval();

		if (tfp) {
			tfp->dump(vcd_time++);
		}

#ifdef RVFI_TRACE
		if (rtrace.f && RVFI(valid)) {
			const retire r = { cycles, RVFI(order), RVFI(pc_rdata), RVFI(insn), RVFI(rd_addr), RVFI(rd_wdata),
				RVFI(mem_addr), RVFI(mem_rmask), RVFI(mem_wmask), RVFI(mem_rdata), RVFI(mem_wdata),
				RVFI(trap) != 0, RVFI(intr) != 0 };
			rtrace_add(&rtrace, &r);
		}
#endif

		if (top.MemWriteM && top.ALUResultM == SIGNATURE_ADDR) {
			signature_value = top.WriteDataM;
			signature_seen = true;
		}

		if (!archtest_mem.empty() && top.MemWriteM) {

			if (top.ALUResultM == HALT_ADDR) {
				halted = true;
			}

			else if (top.ALUResultM >= ARCHTEST_MEM_BASE &&
				top.ALUResultM < ARCHTEST_MEM_BASE + ARCHTEST_MEM_SIZE) {

				// ALUResultM is the byte address; byteEnable says which
				// lanes of the aligned XLEN-bit word are written, and
				// WriteDataM has the value in its low bits
				uint32_t off = (top.ALUResultM & ~static_cast<uint32_t>(XBYTES - 1)) - ARCHTEST_MEM_BASE;
				uint64_t wd  = top.WriteDataM;

				for (int i = 0, n = 0; i < XBYTES; i++) {

					if (top.byteEnable & (1u << i)) {
						archtest_mem[off + i] = (wd >> (8 * n++)) & 0xff;
					}

				}

			}

		}

		// x0 writes are architecturally invisible (this core's regfile fix
		// means they never change the read value of x0), so they're left
		// out here to match what a golden model's own commit log will show.
		if (trace_fp && top.RegWriteW && top.RdW != 0) {
			unsigned long long retired_pc = top.PCPlus4W - 4;
			std::fprintf(trace_fp, "%0*llx %02x %0*llx\n", XLEN / 4, retired_pc, top.RdW,
				XLEN / 4, static_cast<unsigned long long>(top.ResultW));
		}

	}

	top.final();

#ifdef RVFI_TRACE
	rtrace_close(&rtrace); // the last checkpoint written
#endif

	if (tfp) {
		tfp->close();
	}

	if (trace_fp) {
		std::fclose(trace_fp);
	}

	if (!archtest_mem.empty()) {

		if (!halted) {
			std::fprintf(stderr, "%-12s TIMEOUT after %llu cycles (no halt write to 0x%08x)\n",
				testname, static_cast<unsigned long long>(cycles), HALT_ADDR);
			return 2;
		}

		FILE* sig_fp = std::fopen(sig_path, "w");

		for (uint32_t addr = sig_start; addr < sig_end; addr += 4) {
			uint32_t off = addr - ARCHTEST_MEM_BASE;
			uint32_t word = archtest_mem[off] | (archtest_mem[off + 1] << 8) |
				(archtest_mem[off + 2] << 16) | (archtest_mem[off + 3] << 24);
			std::fprintf(sig_fp, "%08x\n", word);
		}

		std::fclose(sig_fp);

		std::printf("%-12s DONE (%llu cycles)\n", testname, static_cast<unsigned long long>(cycles));
		return 0;

	}

	if (!signature_seen) {
		std::fprintf(stderr, "%-12s TIMEOUT after %llu cycles (no signature write to 0x%08x)\n",
			testname, static_cast<unsigned long long>(cycles), SIGNATURE_ADDR);
		return 2;
	}

	if (signature_value == 1) {
		std::printf("%-12s PASS (%llu cycles)\n", testname, static_cast<unsigned long long>(cycles));
		return 0;
	}

	uint32_t testnum = signature_value >> 1;
	std::fprintf(stderr, "%-12s FAIL: test case %u (signature=0x%08x) after %llu cycles\n",
		testname, testnum, signature_value, static_cast<unsigned long long>(cycles));
	return 1;

}
