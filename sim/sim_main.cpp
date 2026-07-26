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
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vtop.h"

static constexpr uint32_t SIGNATURE_ADDR = 0x1ffc;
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
    }

    top.final();
    if (tfp) tfp->close();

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
