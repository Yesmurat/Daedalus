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
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vtop.h"

static constexpr uint32_t SIGNATURE_ADDR = 0x80002ffc;
static constexpr vluint64_t MAX_CYCLES = 200000;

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

    top.clk = 0;
    top.clr = 1;
    top.eval();
    if (tfp) tfp->dump(vcd_time++);

    bool signature_seen = false;
    uint32_t signature_value = 0;
    vluint64_t cycles = 0;

    for (; cycles < MAX_CYCLES && !signature_seen; cycles++) {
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

    if (!signature_seen) {
        std::fprintf(stderr, "%-12s TIMEOUT after %llu cycles (no signature write to 0x%04x)\n",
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
