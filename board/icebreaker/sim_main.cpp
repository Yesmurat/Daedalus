// Verilator testbench for the whole iCEBreaker build (board/icebreaker/
// icebreaker_top.sv): the SoC running the demo firmware from the same memory images the
// bitstream is built with. CLK is toggled once per core clock cycle (the
// PLL model, pll_model.sv, passes it through), and time is kept in those
// cycles at the PLL's output rate, CLK_HZ.
//
// Plays the part of the host and the LEDs: decodes the UART TX line (8N1)
// and prints what arrives, and prints the LEDs whenever they change. Runs
// for +SECONDS=<s> of simulated time (default 2.5), then checks the demo
// did what it should - sent the greeting, and counted at least to 2 on the
// LEDs, a second apart - exiting non-zero if not.
//
// Set SIM_VCD=<path> to dump a waveform (large: it's millions of cycles).
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>
#include <verilated.h>
#include <verilated_vcd_c.h>
#include "Vicebreaker_top.h"

// The core clock rate, from the Makefile (-DCLK_HZ): it must match the PLL
// settings in icebreaker_top.sv, and BAUD its soc parameter.
#ifndef CLK_HZ
#error "build with -DCLK_HZ=<core clock in Hz> (see the Makefile)"
#endif
static constexpr uint64_t BAUD = 115200;
static constexpr uint64_t CLKS_PER_BIT = (CLK_HZ + BAUD / 2) / BAUD;

static constexpr const char* GREETING = "Hello from Daedalus";

int main(int argc, char** argv) {
    VerilatedContext contextp;
    contextp.commandArgs(argc, argv);

    double seconds = 2.5;
    std::string arg = contextp.commandArgsPlusMatch("SECONDS=");
    if (arg.size() > strlen("+SECONDS=")) seconds = atof(arg.c_str() + strlen("+SECONDS="));
    const uint64_t max_cycles = static_cast<uint64_t>(seconds * CLK_HZ);

    Vicebreaker_top top{&contextp};

    VerilatedVcdC* tfp = nullptr;
    uint64_t vcd_time = 0;
    if (const char* vcd_path = getenv("SIM_VCD")) {
        contextp.traceEverOn(true);
        tfp = new VerilatedVcdC;
        top.trace(tfp, 99);
        tfp->open(vcd_path);
    }

    top.CLK = 0;
    top.BTN_N = 1; // not pressed
    top.eval();

    // UART receiver state: on a falling edge from idle, sample each bit in
    // the middle of its period.
    std::string received;
    bool in_frame = false;
    uint64_t frame_start = 0;
    unsigned bit_index = 0, byte = 0;
    int prev_tx = 1;

    // LEDs: LED1-5 as a 5-bit count, plus red/green.
    int prev_leds = -1;
    unsigned max_count = 0;
    uint64_t count_change_cycle[3] = {0, 0, 0}; // when the count first hit 0, 1, 2

    for (uint64_t cycle = 0; cycle < max_cycles; cycle++) {
        top.CLK = 1;
        top.eval();
        if (tfp) tfp->dump(vcd_time++);
        top.CLK = 0;
        top.eval();
        if (tfp) tfp->dump(vcd_time++);

        int tx = top.TX;
        if (!in_frame) {
            if (prev_tx == 1 && tx == 0) {
                in_frame = true;
                frame_start = cycle;
                bit_index = 0;
                byte = 0;
            }
        } else {
            // Data bit i is centred at 1.5 + i bit periods after the start edge.
            uint64_t centre = frame_start + CLKS_PER_BIT * (2 * bit_index + 3) / 2;
            if (cycle == centre) {
                if (bit_index < 8) {
                    byte |= static_cast<unsigned>(tx) << bit_index;
                    bit_index++;
                } else {
                    if (tx != 1) std::printf("[uart] framing error (no stop bit)\n");
                    received += static_cast<char>(byte);
                    std::putchar(static_cast<int>(byte));
                    std::fflush(stdout);
                    in_frame = false;
                }
            }
        }
        prev_tx = tx;

        int leds = top.LED1 | (top.LED2 << 1) | (top.LED3 << 2) | (top.LED4 << 3) |
                   (top.LED5 << 4) | ((!top.LEDR_N) << 5) | ((!top.LEDG_N) << 6);
        if (leds != prev_leds) {
            unsigned count = leds & 0x1f;
            std::printf("[%7.3f s] LED1-5 = %c%c%c%c%c (%2u)  red %s  green %s\n",
                        static_cast<double>(cycle) / CLK_HZ,
                        (leds & 16) ? '1' : '0', (leds & 8) ? '1' : '0', (leds & 4) ? '1' : '0',
                        (leds & 2) ? '1' : '0', (leds & 1) ? '1' : '0', count,
                        (leds & 32) ? "on " : "off", (leds & 64) ? "on " : "off");
            if (count < 3 && count_change_cycle[count] == 0) count_change_cycle[count] = cycle;
            if (count > max_count) max_count = count;
            prev_leds = leds;
        }
    }

    top.final();
    if (tfp) tfp->close();

    bool greeted = received.find(GREETING) != std::string::npos;
    // The count must step 1 -> 2 one second apart (to within a millisecond).
    double step = static_cast<double>(count_change_cycle[2]) - count_change_cycle[1];
    bool counted = max_count >= 2 && step > 0.999 * CLK_HZ && step < 1.001 * CLK_HZ;

    std::printf("\n%s: greeting %s, LED count reached %u%s\n",
                greeted && counted ? "PASS" : "FAIL",
                greeted ? "received" : "NOT received", max_count,
                counted ? " at 1 s intervals" : " (expected >= 2, 1 s apart)");
    return greeted && counted ? 0 : 1;
}
