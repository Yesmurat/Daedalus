# Daedalus

[![CI](https://github.com/Yesmurat/Daedalus/actions/workflows/ci.yml/badge.svg)](https://github.com/Yesmurat/Daedalus/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A 5-stage in-order **RV32IM** core in SystemVerilog: verified against
riscv-tests, riscv-arch-test and Spike, formally verified with riscv-formal,
and taken through an FPGA board build and an ASIC flow in SkyWater SKY130 -
all with open-source tools.

| | |
|---|---|
| **ISA** | RV32IM + Zicsr + Zicntr, machine mode: CSRs, exceptions, timer/software/external interrupts |
| **Pipeline** | IF / ID / EX / MEM / WB with forwarding, branch prediction at fetch, 2-cycle multiplier, 34-cycle divider |
| **Memory** | ports that can stall; direct-mapped instruction and data caches (write-back, or write-through with a write buffer) in front of a slow main memory, as an option |
| **Performance** | 2.751 CoreMark/MHz, CPI 1.16; 2.638 with 4 KB caches and 10-cycle memory |
| **ASIC** | SKY130: 122 MHz, 0.45 mm², DRC/LVS clean |
| **FPGA** | iCE40 UP5K 17.6 MHz, HX8K 40.5 MHz; runs on an iCEBreaker at 16.875 MHz |
| **Verification** | 62 riscv-tests, 5 interrupt tests, 39 riscv-arch-tests, Spike trace comparison, 184 riscv-formal checks (92 with single-cycle memories, 92 with stalling memory), randomized cache tests, gate-level simulation of every netlist |

## Architecture

```mermaid
flowchart LR
    IF["IF\nfetch + branch prediction"] --> ID["ID\ndecode + register file"]
    ID --> EX["EX\nALU / branches / multiply, divide"]
    EX --> MEM["MEM\ndata memory + redirect"]
    MEM --> WB["WB\nwriteback"]
    WB -.forward.-> EX
    MEM -.forward.-> EX
    MEM -.redirect on mispredict.-> IF
```

The classic Harris & Harris pipeline, reworked for speed: branches are
predicted at fetch (a static rule plus per-branch 2-bit counters),
forwarding selects are computed a stage early, the register file and
memories are synchronous block RAM addressed a cycle ahead, the multiplier
is split over EX and MEM, and the divider is iterative. Details in
[docs/architecture.md](docs/architecture.md).

## Quick start

```
git clone --recurse-submodules https://github.com/Yesmurat/Daedalus.git
cd Daedalus
sudo apt install verilator gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf \
    python3 python3-click yosys nextpnr-ice40 fpga-icestorm
make test
```

```
add          PASS (501 cycles)
...
remu         PASS (367 cycles)
```

Tested on Ubuntu 24.04, as in CI.

## Make targets

| Command | What it does | Time |
|---|---|---|
| `make test` | riscv-tests (62) and interrupt tests (5) in Verilator | seconds |
| `make rand-test` | the same from randomized initial state | seconds |
| `make stall-test` | the same with both memories stalling at random | seconds |
| `make cache-test` | the same through caches, in eight configurations; then the caches under random traffic | ~1 min |
| `make spike-check` | retirement trace vs. Spike (builds Spike first) | minutes |
| `make arch-test-check` | riscv-arch-test signatures vs. Spike | ~1 min |
| `make formal` | riscv-formal: 92 checks, twice: single-cycle and stalling memory | ~7 min |
| `make mdu-test` | multiplier/divider vs. a C++ model | seconds |
| `make synth` / `synth-test` | Yosys synthesis / riscv-tests on its netlist | ~1 min |
| `make pnr` | nextpnr place and route, iCE40 UP5K and HX8K | ~1 min |
| `make board-sim` / `board` / `board-netlist-sim` | iCEBreaker: simulation, bitstream, netlist simulation | seconds to ~5 min |
| `make coremark` | CoreMark on the SoC | ~40 s |
| `make coremark-cache` / `cache-sweep` | CoreMark with caches / against cache size and memory latency | ~1 min / ~4 min |
| `make asic` / `asic-test` | SKY130 RTL to GDSII / riscv-tests on the routed netlist (needs Docker) | ~10 min |

## Documentation

- [docs/architecture.md](docs/architecture.md) - the pipeline and why it's built that way
- [docs/verification.md](docs/verification.md) - every check, how it works, and the bugs planted to prove it catches them
- [docs/fpga.md](docs/fpga.md) - synthesis, place and route, what each design change did to Fmax, the iCEBreaker build
- [docs/asic.md](docs/asic.md) - the SKY130 flow, timing, sign-off checks
- [docs/performance.md](docs/performance.md) - CoreMark, where the cycles go, each optimization step, what caches cost
- [cache/README.md](cache/README.md) - the caches, the memory bus and the memory model

## Repository layout

```
rtl/            the core: riscv.sv, datapath, control, pipeline registers, multiplier, divider
sim/            Verilator testbench (RTL and netlists); sim/mdu/, sim/cache/ test the multiplier/divider and caches
tests/          vendored riscv-tests (rv32ui, rv32um) and riscv-arch-test (I, M), test environment
formal/         riscv-formal configuration and wrapper
synth/          Yosys synthesis and nextpnr place and route
cache/          instruction and data caches, memory bus arbiter, latency-model main memory
soc/            SoC around the core (memories, UART, LEDs, timer) and demo firmware
board/          iCEBreaker build
bench/          CoreMark and its port to the SoC
asic/           SKY130 flow (OpenROAD-flow-scripts in Docker)
scripts/        hex conversion, Spike comparison, report formatting
vendor/         submodules: Spike, riscv-formal, SymbiYosys
```

## Background

I first built and verified this in Summer 2025 with Questa, then lost the
test programs, so I rebuilt verification from scratch around the upstream
test suites - and kept going from there.

## License

My code is MIT ([LICENSE](LICENSE)). Vendored code keeps its own license:
riscv-tests BSD-3-Clause ([tests/riscv-tests/LICENSE](tests/riscv-tests/LICENSE)),
riscv-arch-test BSD-3-Clause/Apache-2.0 ([tests/riscv-arch-test/](tests/riscv-arch-test/)),
CoreMark Apache-2.0 ([bench/coremark/LICENSE.md](bench/coremark/LICENSE.md)),
and the submodules (Spike BSD-3-Clause, riscv-formal and SymbiYosys ISC).
