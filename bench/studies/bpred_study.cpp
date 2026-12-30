/*
Branch predictors replayed over the benchmarks' branch traces, to size them
before building any (Phase 7).

Usage: bpred_study <hex> <trace>, a program's memory image and its +BTRACE
(bench/sim_main.cpp). Prints one "name wrong total" line per predictor:

	branches	conditional branches: direction mispredictions
	returns		jalr that are returns (rs1 a link register): without a
			return-address stack (all wrong), and with one of each depth
	indirect	the other jalr: all wrong now; with a BTB of each size

Today's predictor (rtl/common/branch_predictor.sv) is "bimodal-128": backward
taken, forward not, and a 2-bit counter per PC saying to do the opposite.
gshare-N-H indexes N such counters with the PC XOR the last H outcomes.
*/
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

struct Direction {

	std::string          name;
	unsigned             entries, history_bits;
	std::vector<uint8_t> table;
	uint64_t             history = 0, wrong = 0;

	Direction(unsigned n, unsigned h) : entries(n), history_bits(h), table(n, 0) {

		name = (h ? "gshare-" + std::to_string(n) + "-" + std::to_string(h)
		          : "bimodal-" + std::to_string(n));

	}

	void branch(uint64_t pc, bool backward, bool taken) {

		unsigned index = ((pc >> 2) ^ (history & ((1u << history_bits) - 1))) & (entries - 1);
		uint8_t& c     = table[index];

		if ((backward ^ (c >> 1)) != taken) {
			wrong++;
		}

		// count towards "disagree" when the static rule was wrong
		if (taken != backward) {
			c += c < 3;
		}

		else {
			c -= c > 0;
		}

		history = history << 1 | taken;

	}

};

struct ReturnStack {

	unsigned              depth, top = 0;
	std::vector<uint64_t> slots;
	uint64_t              wrong = 0;

	explicit ReturnStack(unsigned d) : depth(d), slots(d, 0) {}

	void push(uint64_t a) {

		top        = (top + 1) % depth;
		slots[top] = a;

	}

	void pop(uint64_t actual) {

		wrong += slots[top] != actual;
		top    = (top + depth - 1) % depth;

	}

};

struct Btb {

	unsigned              entries;
	std::vector<uint64_t> tag, target;
	uint64_t              wrong = 0;

	explicit Btb(unsigned n) : entries(n), tag(n, ~0ull), target(n, 0) {}

	void jump(uint64_t pc, uint64_t actual) {

		unsigned i = (pc >> 2) & (entries - 1);

		wrong    += tag[i] != pc || target[i] != actual;
		tag[i]    = pc;
		target[i] = actual;

	}

};

// The program's words, as scripts/elf2hex.py writes them: from RAM's base
static std::vector<uint32_t> load(const char* path) {

	std::vector<uint32_t> mem(1u << 16, 0);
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
	std::vector<Direction> directions;

	for (unsigned n : {64, 128, 256, 512, 1024})
		directions.emplace_back(n, 0);

	for (unsigned n : {128, 256, 512, 1024})
		for (unsigned h : {2, 4, 6, 8})
			directions.emplace_back(n, h);

	std::vector<ReturnStack> stacks;

	for (unsigned d : {1, 2, 4, 8, 16})
		stacks.emplace_back(d);

	std::vector<Btb> btbs;

	for (unsigned n : {4, 16, 64})
		btbs.emplace_back(n);

	uint64_t branches = 0, returns = 0, indirect = 0;
	FILE* f = std::fopen(argv[2], "r");

	if (!f) {
		std::perror(argv[2]);
		return 2;
	}

	unsigned long long pc, target;
	int taken;

	while (std::fscanf(f, "%llx %llx %d", &pc, &target, &taken) == 3) {

		uint32_t insn   = mem[((pc - 0x80000000ull) >> 2) & (mem.size() - 1)];
		unsigned opcode = insn & 0x7f, rd = insn >> 7 & 0x1f, rs1 = insn >> 15 & 0x1f;
		bool     link_rd = rd == 1 || rd == 5, link_rs1 = rs1 == 1 || rs1 == 5;

		if (opcode == 0x63) {

			branches++;

			for (auto& p : directions)
				p.branch(pc, insn >> 31, taken);

			continue;

		}

		// the spec's return-address stack hints: pop for a jalr through a
		// link register (unless it's also the destination), push for a link
		// register destination
		if (opcode == 0x67) {

			if (link_rs1 && rd != rs1) {

				returns++;

				for (auto& s : stacks)
					s.pop(target);

			}

			else {

				indirect++;

				for (auto& b : btbs)
					b.jump(pc, target);

			}

		}

		if (link_rd) {

			for (auto& s : stacks)
				s.push(pc + 4);

		}

	}

	std::fclose(f);

	for (auto& p : directions)
		std::printf("%s %llu %llu\n", p.name.c_str(), (unsigned long long)p.wrong, (unsigned long long)branches);

	std::printf("ras-0 %llu %llu\n", (unsigned long long)returns, (unsigned long long)returns);

	for (auto& s : stacks)
		std::printf("ras-%u %llu %llu\n", s.depth, (unsigned long long)s.wrong, (unsigned long long)returns);

	std::printf("btb-0 %llu %llu\n", (unsigned long long)indirect, (unsigned long long)indirect);

	for (auto& b : btbs)
		std::printf("btb-%u %llu %llu\n", b.entries, (unsigned long long)b.wrong, (unsigned long long)indirect);

	return 0;

}
