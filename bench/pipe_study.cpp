/*
Deeper pipelines replayed over a program's instruction trace, to cost their
extra stalls before building any (plan.md, step 32).

Usage: pipe_study <hex> <trace>, a program's memory image and its +ITRACE
(bench/sim_main.cpp; - reads stdin). Single issue, in order, no memory system:
an instruction enters EX a cycle after the one before, later if an operand
isn't ready, the unit is busy or fetch was redirected. Prints one "name cycles
instructions operand-stalls unit-stalls redirect-cycles taken-cycles" line per
pipeline. "base" is today's, and should count as the RTL does.
*/
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

struct Pipeline {

	const char* name;
	unsigned    redirect;  // cycles lost to a mispredict
	unsigned    alu;       // cycles from EX to a dependent's EX: 1 = back to back
	unsigned    load;      // the same for a load, lui, jal, jalr or CSR read
	unsigned    mul;       // and for a multiply or divide
	unsigned    taken;     // cycles lost to a correctly predicted taken branch or jump

	uint64_t next = 0, operand = 0, unit = 0, redirected = 0, jumped = 0;
	uint64_t ready[32] = {};

	void instruction(uint32_t insn, bool redirects, bool falls_through) {

		unsigned opcode = insn & 0x7f, rd = insn >> 7 & 0x1f, funct3 = insn >> 12 & 7;
		unsigned rs1 = insn >> 15 & 0x1f, rs2 = insn >> 20 & 0x1f;
		bool     muldiv = (opcode == 0x33 || opcode == 0x3b) && insn >> 25 == 1;
		bool     late   = opcode == 0x03 || opcode == 0x37 || opcode == 0x6f || opcode == 0x67 ||
		                  (opcode == 0x73 && funct3 != 0);
		bool     writes = opcode != 0x23 && opcode != 0x63 && opcode != 0x0f && !(opcode == 0x73 && funct3 == 0);

		// as hazard.sv compares them: the fields, whether or not they're used
		uint64_t issue = next;

		if (ready[rs1] > issue) {
			issue = ready[rs1];
		}

		if (ready[rs2] > issue) {
			issue = ready[rs2];
		}

		operand += issue - next;

		// EX is held: a multiply a cycle; a divide its setup and a bit a cycle
		unsigned busy = !muldiv ? 0 : funct3 < 4 ? 1 : opcode == 0x3b ? 33 : 65;

		unit += busy;
		next  = issue + 1 + busy;

		if (writes && rd != 0) {
			ready[rd] = issue + busy + (muldiv ? mul : late ? load : alu);
		}

		if (redirects) {
			next       += redirect;
			redirected += redirect;
		}

		else if (!falls_through) {
			next   += taken;
			jumped += taken;
		}

	}

};

// The program's words, as scripts/elf2hex.py writes them: from RAM's base
static std::vector<uint32_t> load(const char* path) {

	std::vector<uint32_t> mem(1u << 20, 0);
	FILE*    f = std::fopen(path, "r");
	char     line[64];
	uint32_t at = 0;

	if (!f) {
		std::perror(path);
		std::exit(2);
	}

	while (std::fgets(line, sizeof(line), f)) {

		if (line[0] == '@') {
			at = std::strtoul(line + 1, nullptr, 16);
			continue;
		}

		if (at < mem.size()) {
			mem[at] = std::strtoul(line, nullptr, 16);
		}

		at++;

	}

	std::fclose(f);

	return mem;

}

int main(int argc, char** argv) {

	if (argc != 3) {
		std::fprintf(stderr, "usage: %s <hex> <trace>\n", argv[0]);
		return 2;
	}

	std::vector<uint32_t> mem = load(argv[1]);

	//                  name              redirect alu load mul taken
	std::vector<Pipeline> pipes = {
		{ "base",                 3, 1, 2, 2, 0 },
		{ "redirect+1",           4, 1, 2, 2, 0 },
		{ "mem2",                 3, 1, 3, 3, 0 },
		{ "mem2,redirect+1",      4, 1, 3, 3, 0 },
		{ "if2",                  4, 1, 2, 2, 1 },
		{ "if2,mem2",             4, 1, 3, 3, 1 },
		{ "if2,mem2,redirect+1",  5, 1, 3, 3, 1 },
		{ "if2,mem2,ex2",         5, 2, 4, 4, 1 },
	};

	FILE* f = std::strcmp(argv[2], "-") ? std::fopen(argv[2], "r") : stdin;

	if (!f) {
		std::perror(argv[2]);
		return 2;
	}

	uint64_t instructions = 0;
	unsigned long long pc, next_pc;
	int redirects, next_redirects;
	bool more = std::fscanf(f, "%llx %d", &pc, &redirects) == 2;

	while (more) {

		more = std::fscanf(f, "%llx %d", &next_pc, &next_redirects) == 2;

		uint32_t insn = mem[((pc - 0x80000000ull) >> 2) & (mem.size() - 1)];
		bool     falls_through = !more || next_pc == pc + 4;

		for (auto& p : pipes)
			p.instruction(insn, redirects, falls_through);

		instructions++;
		pc        = next_pc;
		redirects = next_redirects;

	}

	for (auto& p : pipes)
		std::printf("%s %llu %llu %llu %llu %llu %llu\n", p.name, (unsigned long long)p.next,
			(unsigned long long)instructions, (unsigned long long)p.operand, (unsigned long long)p.unit,
			(unsigned long long)p.redirected, (unsigned long long)p.jumped);

	return 0;

}
