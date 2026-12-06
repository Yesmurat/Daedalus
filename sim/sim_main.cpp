// Verilator harness for the RV32I core.
//
// Runs the design against whatever program is loaded via +IMEM=/+DMEM= and
// watches the data-memory write bus for a store to SIGNATURE_ADDR. Test
// programs (see tests/) write a signature word there using the same encoding
// as upstream riscv-tests: value 1 means every check passed, and an odd value
// (testnum << 1) | 1 means TEST_CASE number `testnum` failed. A run that
// stores neither and burns through MAX_CYCLES is reported as a timeout, which
// usually means the core hung (e.g. stuck in a branch/jump loop it shouldn't
// have taken).
//
// Set SIM_VCD=<path> to additionally dump a waveform for the run.
//
// Set SIM_TRACE=<path> to additionally dump a per-instruction commit trace
// (one line per register writeback: "<pc> <rd> <value>", all hex, no
// prefixes) for comparison against a golden model - see scripts/spike_diff.py.
//
// Set SIM_SIG=<path> (with +SIG_START=/+SIG_END= plusargs) to run in
// riscv-arch-test mode instead: shadows every data-memory write within the
// IMEM+DMEM span (see tests/env/arch_test_link.ld), and on seeing
// RVMODEL_HALT's store to HALT_ADDR (tests/env/model_test.h) dumps
// [SIG_START, SIG_END) to SIM_SIG as one 32-bit hex word per line - the same
// format Spike's own `+signature=`/`+signature-granularity=4` produces, for
// scripts/arch_test_diff.py to compare against.
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>
#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vtop.h"

static constexpr uint32_t SIGNATURE_ADDR = 0x80002ffc;
static constexpr uint32_t HALT_ADDR      = 0x80009ffc;
static constexpr uint32_t ARCHTEST_MEM_BASE = 0x80000000;
static constexpr uint32_t ARCHTEST_MEM_SIZE = 0x10000; // covers IMEM(32K)+DMEM(8K), see arch_test_link.ld
static constexpr vluint64_t MAX_CYCLES = 200000; // default; +MAX_CYCLES=<n> overrides

static uint32_t parse_plusarg_hex(VerilatedContext& contextp, const char* prefix) {
    std::string arg = contextp.commandArgsPlusMatch(prefix);
    size_t prefix_len = strlen(prefix) + 1; // +1 for the leading '+'
    if (arg.size() <= prefix_len) return 0;
    return strtoul(arg.c_str() + prefix_len, nullptr, 16);
}

// Mirrors what rtl/memory/dmem.sv's own $readmemh call loads, so the
// shadow starts from the same initial content (static .data, e.g. arch-test's
// canary words) instead of just zero - only runtime stores get observed on
// the MemWriteM bus, so without this any statically-initialized word would
// silently read back as 0 in the dumped signature.
//
// dmem_flat_base is the flat address RAM word-index 0 corresponds to: since
// dmem.sv decodes a[13:2] as a raw bit-slice (a 16KB-periodic wrap with
// no reference to any particular origin), that's only the same as
// ARCHTEST_MEM_BASE when DMEM's linked origin happens to fall in the first
// 16KB window - not true once DMEM moves further out (see
// tests/env/arch_test_link.ld), so the caller passes DMEM's own origin
// explicitly rather than this function assuming it.
static void load_dmem_hex(const char* path, std::vector<uint8_t>& mem,
                           uint32_t dmem_flat_base, uint32_t mem_base) {
    FILE* f = std::fopen(path, "r");
    if (!f) return;
    char line[256];
    uint32_t word_idx = 0;
    while (std::fgets(line, sizeof(line), f)) {
        size_t len = strlen(line);
        while (len > 0 && (line[len - 1] == '\n' || line[len - 1] == '\r')) line[--len] = '\0';
        if (len == 0) continue;
        if (line[0] == '@') {
            word_idx = strtoul(line + 1, nullptr, 16);
            continue;
        }
        uint32_t word = strtoul(line, nullptr, 16);
        uint32_t off = (dmem_flat_base - mem_base) + word_idx * 4;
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

    const char* sig_path = getenv("SIM_SIG");
    std::vector<uint8_t> archtest_mem;
    uint32_t sig_start = 0, sig_end = 0;
    if (sig_path) {
        archtest_mem.assign(ARCHTEST_MEM_SIZE, 0);
        sig_start = parse_plusarg_hex(contextp, "SIG_START=");
        sig_end   = parse_plusarg_hex(contextp, "SIG_END=");

        std::string dmem_arg = contextp.commandArgsPlusMatch("DMEM=");
        const char* dmem_path = dmem_arg.size() > strlen("+DMEM=")
                                     ? dmem_arg.c_str() + strlen("+DMEM=")
                                     : "dmem.hex";
        // Must match tests/env/arch_test_link.ld's DMEM origin.
        load_dmem_hex(dmem_path, archtest_mem, 0x80008000, ARCHTEST_MEM_BASE);
    }

    top.clk = 0;
    top.clr = 1;
    top.eval();
    if (tfp) tfp->dump(vcd_time++);

    bool signature_seen = false;
    uint32_t signature_value = 0;
    bool halted = false;
    vluint64_t cycles = 0;

    vluint64_t max_cycles = MAX_CYCLES;
    {
        std::string arg = contextp.commandArgsPlusMatch("MAX_CYCLES=");
        if (arg.size() > strlen("+MAX_CYCLES=")) max_cycles = strtoull(arg.c_str() + strlen("+MAX_CYCLES="), nullptr, 10);
    }
    for (; cycles < max_cycles && !signature_seen && !halted; cycles++) {
        // De-assert reset a couple of clock edges in, matching the original
        // Questa testbench's `clr <= 1; #2; clr <= 0;` sequencing.
        if (cycles == 2) top.clr = 0;

        top.clk = 0;
        top.eval();
        if (tfp) tfp->dump(vcd_time++);

        top.clk = 1;
        top.eval();
        if (tfp) tfp->dump(vcd_time++);

        if (top.MemWriteM && top.ALUResultM == SIGNATURE_ADDR) {
            signature_value = top.WriteDataM;
            signature_seen = true;
        }

        if (!archtest_mem.empty() && top.MemWriteM) {
            if (top.ALUResultM == HALT_ADDR) {
                halted = true;
            } else if (top.ALUResultM >= ARCHTEST_MEM_BASE &&
                       top.ALUResultM < ARCHTEST_MEM_BASE + ARCHTEST_MEM_SIZE) {
                // rtl/memory/dmem.sv indexes its RAM with a[AWIDTH+1:2] -
                // i.e. the word-aligned address, with byteEnable separately
                // saying which byte lane(s) within that word - ALUResultM
                // itself is the raw, unaligned byte address (its own low 2
                // bits already are the lane position), so it has to be
                // aligned down first or the lane offsets below get added on
                // top of a byte address that already encodes them.
                uint32_t off = (top.ALUResultM & ~0x3u) - ARCHTEST_MEM_BASE;
                uint32_t wd = top.WriteDataM;
                switch (top.byteEnable) {
                    case 0b0001: archtest_mem[off]     = wd & 0xff; break;
                    case 0b0010: archtest_mem[off + 1] = wd & 0xff; break;
                    case 0b0100: archtest_mem[off + 2] = wd & 0xff; break;
                    case 0b1000: archtest_mem[off + 3] = wd & 0xff; break;
                    case 0b0011:
                        archtest_mem[off]     = wd & 0xff;
                        archtest_mem[off + 1] = (wd >> 8) & 0xff;
                        break;
                    case 0b1100:
                        archtest_mem[off + 2] = wd & 0xff;
                        archtest_mem[off + 3] = (wd >> 8) & 0xff;
                        break;
                    case 0b1111:
                        archtest_mem[off]     = wd & 0xff;
                        archtest_mem[off + 1] = (wd >> 8) & 0xff;
                        archtest_mem[off + 2] = (wd >> 16) & 0xff;
                        archtest_mem[off + 3] = (wd >> 24) & 0xff;
                        break;
                    default: break; // no write
                }
            }
        }

        // x0 writes are architecturally invisible (this core's regfile fix
        // means they never change the read value of x0), so they're left
        // out here to match what a golden model's own commit log will show.
        if (trace_fp && top.RegWriteW && top.RdW != 0) {
            uint32_t retired_pc = top.PCPlus4W - 4;
            std::fprintf(trace_fp, "%08x %02x %08x\n", retired_pc, top.RdW, top.ResultW);
        }
    }

    top.final();
    if (tfp) tfp->close();
    if (trace_fp) std::fclose(trace_fp);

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
