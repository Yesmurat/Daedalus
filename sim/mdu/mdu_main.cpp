// Random-operand test of the M extension's arithmetic: the multiplier and
// divider (rtl/common/) against a C++ model of the ISA's definitions.
//
// riscv-formal checks the pipeline around these units with stand-in
// functions (ALTOPS) - it can't reason about 32-bit multiplication and
// division in practice - so the arithmetic itself is checked here and by
// the riscv-tests/riscv-arch-test M suites: every pairing of a set of edge
// values, then random operands. Each divide must also take exactly the
// divider's latency.
//
// Usage: Vmdu_tb [+RANDOM=<count>] [+SEED=<n>]
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <random>
#include <string>
#include <verilated.h>
#include "Vmdu_tb.h"

static constexpr int DIV_CYCLES = 34; // cycles a divide spends in EX (divider.sv)

static const char* MUL_NAME[4] = {"mul", "mulh", "mulhsu", "mulhu"};
static const char* DIV_NAME[4] = {"div", "divu", "rem", "remu"};

// The ISA's definitions (RISC-V unprivileged spec, "M" chapter).
static uint32_t ref_mul(int op, uint32_t a, uint32_t b) {
    int64_t sa = static_cast<int32_t>(a), sb = static_cast<int32_t>(b);
    uint64_t ua = a, ub = b;
    switch (op) {
        case 0: return static_cast<uint32_t>(ua * ub);
        case 1: return static_cast<uint32_t>(static_cast<uint64_t>(sa * sb) >> 32);
        case 2: return static_cast<uint32_t>(static_cast<uint64_t>(sa * static_cast<int64_t>(ub)) >> 32);
        default: return static_cast<uint32_t>((ua * ub) >> 32);
    }
}

static uint32_t ref_div(int op, uint32_t a, uint32_t b) {
    int32_t sa = static_cast<int32_t>(a), sb = static_cast<int32_t>(b);
    switch (op) {
        case 0: // div
            if (b == 0) return 0xffffffffu;
            if (sa == INT32_MIN && sb == -1) return a;
            return static_cast<uint32_t>(sa / sb);
        case 1: // divu
            return b == 0 ? 0xffffffffu : a / b;
        case 2: // rem
            if (b == 0) return a;
            if (sa == INT32_MIN && sb == -1) return 0;
            return static_cast<uint32_t>(sa % sb);
        default: // remu
            return b == 0 ? a : a % b;
    }
}

int main(int argc, char** argv) {
    VerilatedContext contextp;
    contextp.commandArgs(argc, argv);

    long random_count = 200000;
    std::string arg = contextp.commandArgsPlusMatch("RANDOM=");
    if (arg.size() > strlen("+RANDOM=")) random_count = atol(arg.c_str() + strlen("+RANDOM="));
    unsigned seed = 1;
    arg = contextp.commandArgsPlusMatch("SEED=");
    if (arg.size() > strlen("+SEED=")) seed = static_cast<unsigned>(atol(arg.c_str() + strlen("+SEED=")));

    Vmdu_tb top{&contextp};
    auto tick = [&] {
        top.clk = 1;
        top.eval();
        top.clk = 0;
        top.eval();
    };

    top.clk = 0;
    top.rst = 1;
    top.div_start = 0;
    tick();
    top.rst = 0;

    long mul_checked = 0, div_checked = 0, errors = 0;
    auto fail = [&](const char* name, uint32_t a, uint32_t b, uint32_t got, uint32_t want) {
        if (errors++ < 10)
            std::printf("FAIL: %s 0x%08x, 0x%08x = 0x%08x, expected 0x%08x\n", name, a, b, got, want);
    };

    // A multiply: operands in, one clock, result out (the unit is pipelined;
    // this test just doesn't overlap them).
    auto check_mul = [&](int op, uint32_t a, uint32_t b) {
        top.mul_a = a;
        top.mul_b = b;
        top.mul_op = op;
        top.eval();
        tick();
        uint32_t want = ref_mul(op, a, b);
        if (top.mul_result != want) fail(MUL_NAME[op], a, b, top.mul_result, want);
        mul_checked++;
    };

    // A divide: start held high, as while it sits in EX, until busy drops;
    // the result is registered at the end of that last cycle.
    auto check_div = [&](int op, uint32_t a, uint32_t b) {
        top.div_a = a;
        top.div_b = b;
        top.div_op = op;
        top.div_start = 1;
        top.eval();
        int cycles = 1;
        while (top.div_busy) {
            tick();
            cycles++;
            if (cycles > 2 * DIV_CYCLES) break;
        }
        tick(); // the last cycle: not busy, result registered
        top.div_start = 0;
        top.eval();
        tick(); // between divides: back to idle
        uint32_t want = ref_div(op, a, b);
        if (top.div_result != want) fail(DIV_NAME[op], a, b, top.div_result, want);
        if (cycles != DIV_CYCLES) {
            if (errors++ < 10)
                std::printf("FAIL: %s 0x%08x, 0x%08x took %d cycles in EX, expected %d\n",
                            DIV_NAME[op], a, b, cycles, DIV_CYCLES);
        }
        div_checked++;
    };

    // Every pairing of the edge values, for every operation.
    const uint32_t edge[] = {0x00000000, 0x00000001, 0x00000002, 0x00000003, 0x7fffffff,
                             0x80000000, 0x80000001, 0xfffffffe, 0xffffffff, 0x0000ffff,
                             0x00010000, 0xffff0000, 0x0000fffe, 0x00008000, 0xffff8000,
                             0x55555555, 0xaaaaaaaa, 0x12345678, 0xedcba988};
    for (uint32_t a : edge)
        for (uint32_t b : edge)
            for (int op = 0; op < 4; op++) {
                check_mul(op, a, b);
                check_div(op, a, b);
            }

    // Random operands - including small and sign-extended ones, so divides
    // also see quotients of every size, not just 0 and 1.
    std::mt19937 rng(seed);
    auto operand = [&] {
        uint32_t x = rng();
        switch (rng() % 4) {
            case 0: return x;                                   // full width
            case 1: return x >> (rng() % 32);                   // small positive
            case 2: return static_cast<uint32_t>(-(int32_t)(x >> (rng() % 32))); // small negative
            default: return x & 0xffff;                         // 16-bit
        }
    };
    for (long i = 0; i < random_count; i++) {
        int op = rng() % 4;
        uint32_t a = operand(), b = operand();
        check_mul(op, a, b);
        if (i % 10 == 0) check_div(op, a, b); // divides take 36 cycles each here
    }

    top.final();
    std::printf("%s: %ld multiplies, %ld divides checked (seed %u)\n", errors ? "FAIL" : "PASS",
                mul_checked, div_checked, seed);
    return errors ? 1 : 0;
}
