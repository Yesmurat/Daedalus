/*
The data side of Phase 7, replayed over a program's loads and stores before
building anything: a stride prefetcher, and early restart for loads.

Usage: dpref_study <trace> <cache bytes> <latency>, a +DTRACE of
bench/sim_main.cpp ("<pc> <address> <is a load>" a line). The cache is the
data cache's shape: 2-way LRU, 16-byte lines, write-back, 4-byte words.

Prints the accesses, the misses, and the misses a stride prefetcher would
turn into hits: per load PC (a 16-entry table), once a stride has repeated,
the line of the next address is fetched into a 4-line buffer. Optimistic:
a prefetched line is always there in time and costs the bus nothing.
*/
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <vector>

static constexpr unsigned LINE = 16, WAYS = 2;

struct Cache {

	unsigned              sets;
	std::vector<uint64_t> tag;
	std::vector<uint8_t>  older; // per set: the way to replace

	explicit Cache(unsigned bytes) : sets(bytes / (LINE * WAYS)), tag(sets * WAYS, ~0ull), older(sets, 0) {}

	bool access(uint64_t line) {

		unsigned s = line % sets;

		for (unsigned w = 0; w < WAYS; w++) {

			if (tag[s * WAYS + w] == line) {
				older[s] = w ^ 1;
				return true;
			}

		}

		tag[s * WAYS + older[s]] = line;
		older[s] ^= 1;

		return false;

	}

};

struct Entry {

	uint64_t pc = ~0ull, last = 0;
	int64_t  stride = 0;
	bool     steady = false;

};

int main(int argc, char** argv) {

	if (argc != 4) {
		std::fprintf(stderr, "usage: %s <trace> <cache bytes> <latency>\n", argv[0]);
		return 2;
	}

	FILE* f = std::fopen(argv[1], "r");

	if (!f) {
		std::perror(argv[1]);
		return 2;
	}

	Cache    cache(std::strtoul(argv[2], nullptr, 10));
	Entry    table[16];
	uint64_t buffer[4] = {~0ull, ~0ull, ~0ull, ~0ull};
	unsigned next = 0;
	uint64_t accesses = 0, loads = 0, load_misses = 0, misses = 0, covered = 0;

	unsigned long long pc, addr;
	int load;

	while (std::fscanf(f, "%llx %llx %d", &pc, &addr, &load) == 3) {

		if ((addr >> 28) == 4) {
			continue; // I/O: uncached
		}

		accesses++;
		loads += load;

		uint64_t line = addr / LINE;

		if (!cache.access(line)) {

			misses++;
			load_misses += load;

			for (uint64_t b : buffer) {

				if (b == line) {
					covered++;
					break;
				}

			}

		}

		if (!load) {
			continue;
		}

		Entry& e = table[(pc >> 2) % 16];

		if (e.pc != pc) {
			e = Entry{pc, addr, 0, false};
			continue;
		}

		int64_t stride = static_cast<int64_t>(addr - e.last);
		e.steady = stride != 0 && stride == e.stride;
		e.stride = stride;
		e.last   = addr;

		if (e.steady) {

			// the next line this stream will reach
			uint64_t ahead = addr + stride;

			while (ahead / LINE == line)
				ahead += stride;

			buffer[next] = ahead / LINE;
			next = (next + 1) % 4;

		}

	}

	std::fclose(f);

	std::printf("%llu %llu %llu %llu %llu\n", (unsigned long long)accesses, (unsigned long long)loads,
		(unsigned long long)misses, (unsigned long long)load_misses, (unsigned long long)covered);

	return 0;

}
