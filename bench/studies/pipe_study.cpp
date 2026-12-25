/*
Deeper pipelines replayed over a program's instruction trace, to cost their
extra stalls before building any.

Usage: pipe_study <hex> <trace>, a program's memory image and its +ITRACE
(bench/sim_main.cpp; - reads stdin). Single issue, in order, no memory system:
an instruction enters EX a cycle after the one before, later if an operand
isn't ready, the unit is busy or fetch was redirected. Prints one "name cycles
instructions operand-stalls unit-stalls redirect-cycles taken-cycles" line per
pipeline. "base" is today's, and should count as the RTL does. A last
column counts the taken branches and jumps a branch target buffer (BTB) found
in time (the seven-stage pipeline studied instead of dual-issue: a second
fetch stage with a BTB in the first, and a multiply of three cycles in EX). The div rows retire 2, 3
or 4 quotient bits a cycle; div0 is a divide as fast as an add, the bound.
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
	unsigned    mulbusy;   // cycles a multiply holds EX beyond its first
	unsigned    btb;       // entries of a direct-mapped branch target buffer, 0 for none:
	                       // a hit makes a taken branch or jump free
	unsigned    div32 = 33; // cycles a divide holds EX beyond its first: the W forms
	unsigned    div64 = 65; // and the 64-bit ones (1 bit a cycle, after a cycle's setup)

	uint64_t next = 0, operand = 0, unit = 0, redirected = 0, jumped = 0, hits = 0;
	uint64_t ready[32] = {};
	std::vector<uint64_t> btb_pc, btb_target;

	// whether the BTB has this taken branch's target, then learns it
	bool lookup(uint64_t pc, uint64_t target) {

		if (!btb) {
			return false;
		}

		if (btb_pc.empty()) {
			btb_pc.assign(btb, ~0ull);
			btb_target.assign(btb, 0);
		}

		unsigned index = (pc >> 2) % btb;
		bool     hit   = btb_pc[index] == pc && btb_target[index] == target;

		btb_pc[index]     = pc;
		btb_target[index] = target;

		return hit;

	}

	void instruction(uint32_t insn, uint64_t pc, uint64_t target, bool redirects, bool falls_through) {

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

		// EX is held: a multiply a cycle or more; a divide its setup and a bit a cycle
		unsigned busy = !muldiv ? 0 : funct3 < 4 ? mulbusy : opcode == 0x3b ? div32 : div64;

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

			if (lookup(pc, target)) {
				hits++;
			}

			else {
				next   += taken;
				jumped += taken;
			}

		}

		if (redirects && !falls_through) {
			lookup(pc, target);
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

	//                  name                    redirect alu load mul taken mulbusy btb
	std::vector<Pipeline> pipes = {
		{ "base",                       3, 1, 2, 2, 0, 1, 0 },
		{ "redirect+1",                 4, 1, 2, 2, 0, 1, 0 },
		{ "mem2",                       3, 1, 3, 3, 0, 1, 0 },
		{ "mem2,redirect+1",            4, 1, 3, 3, 0, 1, 0 },
		{ "if2",                        4, 1, 2, 2, 1, 1, 0 },
		{ "if2,mem2",                   4, 1, 3, 3, 1, 1, 0 },
		{ "if2,mem2,redirect+1",        5, 1, 3, 3, 1, 1, 0 },
		{ "if2,mem2,ex2",               5, 2, 4, 4, 1, 1, 0 },
		{ "if2,btb16",                  4, 1, 2, 2, 1, 1, 16 },
		{ "if2,btb64",                  4, 1, 2, 2, 1, 1, 64 },
		{ "if2,btb256",                 4, 1, 2, 2, 1, 1, 256 },
		{ "if2,mem2,btb16",             4, 1, 3, 3, 1, 1, 16 },
		{ "if2,mem2,btb64",             4, 1, 3, 3, 1, 1, 64 },
		{ "if2,mem2,btb256",            4, 1, 3, 3, 1, 1, 256 },
		{ "mul3",                       3, 1, 2, 2, 0, 2, 0 },
		{ "mul3pipe",                   3, 1, 2, 3, 0, 0, 0 },
		{ "if2,mem2,btb64,mul3",        4, 1, 3, 3, 1, 2, 64 },
		{ "if2,mem2,btb64,mul3pipe",    4, 1, 3, 5, 1, 0, 64 },
		{ "div2bit",                    3, 1, 2, 2, 0, 1, 0, 17, 33 },
		{ "div3bit",                    3, 1, 2, 2, 0, 1, 0, 12, 23 },
		{ "div4bit",                    3, 1, 2, 2, 0, 1, 0, 9, 17 },
		{ "div0",                       3, 1, 2, 2, 0, 1, 0, 0, 0 },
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
			p.instruction(insn, pc, next_pc, redirects, falls_through);

		instructions++;
		pc        = next_pc;
		redirects = next_redirects;

	}

	for (auto& p : pipes)
		std::printf("%s %llu %llu %llu %llu %llu %llu %llu\n", p.name, (unsigned long long)p.next,
			(unsigned long long)instructions, (unsigned long long)p.operand, (unsigned long long)p.unit,
			(unsigned long long)p.redirected, (unsigned long long)p.jumped, (unsigned long long)p.hits);

	return 0;

}
