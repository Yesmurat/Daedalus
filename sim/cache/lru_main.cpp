// Unit test of the caches' replacement (rtl/cache/cache_lru.sv) against a C++
// model of least-recently-used: random touches (a hit or a finished fill,
// any set and way) and random valid bits, and every cycle the victim the
// hardware names for a random set must be the model's - the lowest invalid
// way if there is one, else the way touched longest ago.
//
// Replacement can't make a cache compute a wrong value, only a slow one, so
// the memory-system tests can't catch a broken policy; this does.
//
// Usage: Vlru +CYCLES=<n> +SEED=<n>   (built for one SETS/WAYS, see Makefile)
#include "Vcache_lru.h"
#include "verilated.h"

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <vector>

static std::mt19937 rng;
static uint32_t rnd(uint32_t n) { return std::uniform_int_distribution<uint32_t>(0, n - 1)(rng); }

static long plusarg(int argc, char** argv, const char* name, long dflt) {
    std::string key = std::string("+") + name + "=";
    for (int i = 1; i < argc; i++)
        if (std::strncmp(argv[i], key.c_str(), key.size()) == 0) return std::atol(argv[i] + key.size());
    return dflt;
}

int main(int argc, char** argv) {
    Verilated::commandArgs(argc, argv);
    const long cycles = plusarg(argc, argv, "CYCLES", 200000);
    rng.seed(static_cast<uint32_t>(plusarg(argc, argv, "SEED", 1)));

    Vcache_lru dut;
    // last[s][w]: when set s's way w was last touched; reset leaves way 0
    // the most recent, as the hardware's ranks 0..WAYS-1 do
    std::vector<std::vector<long>> last(SETS, std::vector<long>(WAYS));
    for (int s = 0; s < SETS; s++)
        for (int w = 0; w < WAYS; w++) last[s][w] = -1 - w;

    auto tick = [&] { dut.clk = 0; dut.eval(); dut.clk = 1; dut.eval(); };
    dut.rst = 1; dut.touch = 0; dut.touch_set = 0; dut.touch_way = 0; dut.set = 0; dut.valid = 0;
    tick(); tick();
    dut.rst = 0;

    long checked = 0;
    for (long t = 0; t < cycles; t++) {
        // the victim for a random set, with random valid bits (mostly all valid)
        uint32_t set   = rnd(SETS);
        uint32_t valid = rnd(4) ? (1u << WAYS) - 1 : rnd(1u << WAYS);
        dut.set = set; dut.valid = valid;
        dut.touch = rnd(3) != 0;
        uint32_t ts = rnd(4) ? set : rnd(SETS), tw = rnd(WAYS); // often the same set
        dut.touch_set = ts; dut.touch_way = tw;
        dut.clk = 0; dut.eval();

        int want = -1;
        for (int w = 0; w < WAYS && want < 0; w++)
            if (!(valid >> w & 1)) want = w;
        if (want < 0) {
            want = 0;
            for (int w = 1; w < WAYS; w++)
                if (last[set][w] < last[set][want]) want = w;
        }
        if (static_cast<int>(dut.victim) != want) {
            std::printf("FAIL at cycle %ld: set %u, valid %x: victim %u, expected %d\n",
                        t, set, valid, static_cast<unsigned>(dut.victim), want);
            return 1;
        }
        checked++;

        if (dut.touch) last[ts][tw] = t;
        dut.clk = 1; dut.eval();
    }
    std::printf("PASS: %ld victims checked\n", checked);
    return 0;
}
