// Randomized test of the cached memory system (cache/memsys.sv: both
// caches, the arbiter and the latency-model memory), driven the way the
// core drives it (rtl/riscv.sv's memory protocol) and checked against a
// plain array model of memory:
//
//   - instruction side: every cycle an address; the next cycle, unless
//     IMemStall, the instruction there. Fetch runs mostly sequentially with
//     random jumps; while stalled it repeats the address, or sometimes
//     switches to another one, as a mispredict redirecting fetch does.
//   - data side: every cycle the access in EX (a load, a store of a byte,
//     halfword or word, or nothing), taken by the cache unless it stalls;
//     the next unstalled cycle, a load's word. While stalled, EX holds the
//     access behind the one being served, as the frozen pipeline does - so
//     a cache that took it would be caught.
//
// Addresses mostly fall in a small window that wanders, with jumps
// anywhere in 32 KB (instructions) or 16 KB (data), so every cache size
// sees hits, misses, evictions and conflicting buffered writes.
//
// Usage: Vmemsys +CYCLES=<n> +SEED=<n> [+MEMLAT=<n> +MEMJITTER=<n>]
#include "Vmemsys.h"
#include "verilated.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <vector>

static constexpr uint32_t IBASE = 0x80000000u, IWORDS = 8192; // 32 KB
static constexpr uint32_t DBASE = 0x80010000u, DWORDS = 4096; // 16 KB
static constexpr int      HANG  = 2000; // cycles stalled before calling it a deadlock

static std::mt19937 rng;
static uint32_t rnd(uint32_t n) { return std::uniform_int_distribution<uint32_t>(0, n - 1)(rng); }

// An address in a region: mostly near a window that drifts, sometimes anywhere
struct Stream {
    uint32_t base, words, window = 0;
    uint32_t pick() {
        if (rnd(100) < 2) window = rnd(words);
        if (rnd(100) < 80) return base + 4 * ((window + rnd(64)) % words);
        return base + 4 * rnd(words);
    }
};

// A data access, as EX gives it
struct Access {
    enum Kind { NONE, LOAD, STORE } kind;
    uint32_t addr, wdata, be, rep; // rep: the store's bytes in their lanes
};

static Access next_access(Stream& s) {
    Access x{Access::NONE, s.pick(), 0, 0xf, 0};
    uint32_t kind = rnd(100);
    if (kind < 40) {
        x.kind = Access::LOAD;
    } else if (kind < 70) {
        uint32_t v = rng(), size = rnd(3), lane = rnd(4);
        if (size == 0)      { x.be = 1u << lane; x.rep = (v & 0xff) * 0x01010101u; }
        else if (size == 1) { lane &= 2; x.be = 3u << lane; x.rep = (v & 0xffff) * 0x00010001u; }
        else                { lane = 0; x.rep = v; }
        x.kind = Access::STORE;
        x.addr += lane;
        x.wdata = v;
    }
    return x;
}

static void present(Vmemsys& top, const Access& x) {
    top.DMemReadE  = x.kind == Access::LOAD;
    top.DMemWriteE = x.kind == Access::STORE;
    top.DMemAddrE  = x.addr;
    top.DMemWDataE = x.wdata;
    top.DMemBEE    = x.be;
}

static void write_hex(const std::string& path, const std::vector<uint32_t>& mem) {
    FILE* f = std::fopen(path.c_str(), "w");
    if (!f) { std::perror(path.c_str()); std::exit(2); }
    for (uint32_t w : mem) std::fprintf(f, "%08x\n", w);
    std::fclose(f);
}

int main(int argc, char** argv) {
    uint64_t cycles = 1000000;
    uint32_t seed = 1;
    for (int i = 1; i < argc; i++) {
        if (!std::strncmp(argv[i], "+CYCLES=", 8)) cycles = std::strtoull(argv[i] + 8, nullptr, 10);
        if (!std::strncmp(argv[i], "+SEED=", 6))   seed = std::strtoul(argv[i] + 6, nullptr, 10);
    }
    rng.seed(seed);

    // Random memory contents, given to the model through its files
    std::vector<uint32_t> imem(IWORDS), dmem(DWORDS);
    for (auto& w : imem) w = rng();
    for (auto& w : dmem) w = rng();
    std::string ifile = "cache_imem_" + std::to_string(seed) + ".hex";
    std::string dfile = "cache_dmem_" + std::to_string(seed) + ".hex";
    write_hex(ifile, imem);
    write_hex(dfile, dmem);

    std::vector<std::string> args(argv, argv + argc);
    args.push_back("+IMEM=" + ifile);
    args.push_back("+DMEM=" + dfile);
    args.push_back("+verilator+seed+" + std::to_string(seed));
    std::vector<const char*> cargs;
    for (auto& a : args) cargs.push_back(a.c_str());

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
    uint32_t m_expect = 0, m_addr = 0; //   expecting this word
    uint64_t fetches = 0, loads = 0, stores = 0;
    Access   ex = next_access(dstream);  // the access in EX
    present(top, ex);
    int istalled = 0, dstalled = 0;

    for (uint64_t c = 0; c < cycles; c++) {

        top.eval(); // the outputs for this cycle, from the last edge

        // Instruction side
        uint32_t next;
        if (!top.IMemStall) {
            uint32_t want = imem[((pcf - IBASE) / 4) % IWORDS];
            if (top.RD_instr != want) {
                std::printf("FAIL: cycle %llu: fetch at %08x gave %08x, expected %08x\n",
                            (unsigned long long)c, pcf, top.RD_instr, want);
                return 1;
            }
            fetches++;
            istalled = 0;
            next = rnd(100) < 85 ? IBASE + (pcf - IBASE + 4) % (4 * IWORDS) : istream.pick();
        } else {
            if (++istalled > HANG) { std::printf("FAIL: cycle %llu: fetch stalled %d cycles\n", (unsigned long long)c, HANG); return 1; }
            next = rnd(100) < 5 ? istream.pick() : pcf; // a redirect, or hold
        }
        top.IMemAddr = next;
        pcf = next;

        // Data side: the access in EX is taken this cycle unless stalling
        if (!top.DMemStall) {
            if (m_load) {
                if (top.RD_data != m_expect) {
                    std::printf("FAIL: cycle %llu: load at %08x gave %08x, expected %08x\n",
                                (unsigned long long)c, m_addr, top.RD_data, m_expect);
                    return 1;
                }
                loads++;
            }
            dstalled = 0;
            // EX's access is taken: it moves to MEM, and memory changes now
            uint32_t idx = ((ex.addr - DBASE) / 4) % DWORDS;
            m_load = ex.kind == Access::LOAD;
            m_addr = ex.addr;
            if (m_load) m_expect = dmem[idx];
            if (ex.kind == Access::STORE) {
                for (int b = 0; b < 4; b++)
                    if (ex.be >> b & 1) dmem[idx] = (dmem[idx] & ~(0xffu << 8 * b)) | (ex.rep & (0xffu << 8 * b));
                stores++;
            }
            present(top, ex);
            ex = next_access(dstream); // what EX will hold next
        } else {
            if (++dstalled > HANG) {
                std::printf("FAIL: cycle %llu: data stalled %d cycles\n", (unsigned long long)c, HANG);
                return 1;
            }
            present(top, ex); // not taken; still in EX
        }

        top.eval();
        top.clk = 1; top.eval();
        top.clk = 0;
    }

    std::remove(ifile.c_str());
    std::remove(dfile.c_str());
    std::printf("PASS: %llu fetches, %llu loads, %llu stores checked\n",
                (unsigned long long)fetches, (unsigned long long)loads, (unsigned long long)stores);
    return 0;
}
