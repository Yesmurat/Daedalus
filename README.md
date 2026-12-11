# Daedalus

[![CI](https://github.com/Yesmurat/Daedalus/actions/workflows/ci.yml/badge.svg)](https://github.com/Yesmurat/Daedalus/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A 5-stage in-order **RV32IM** (or **RV64IM**) core in SystemVerilog: verified against
riscv-tests, riscv-arch-test and Spike, formally verified with riscv-formal,
and taken from RTL to GDSII in SkyWater SKY130 - all with open-source tools.

| | |
|---|---|
| **ISA** | RV32IM or RV64IM (`XLEN`) + Zicsr + Zicntr + Zifencei, machine mode: CSRs, exceptions, timer/software/external interrupts |
| **Pipeline** | IF / ID / EX / MEM / WB with forwarding, branch prediction at fetch (and a return-address stack), 2-cycle multiplier, 34-cycle divider |
| **Memory** | split L1: 4 KB instruction (4-way) and data (2-way) caches, LRU, write-back or write-through with a write buffer; one address space; the core ends at AXI4 (memory) and AXI4-Lite (peripherals); or single-cycle RAM |
| **Performance** | 2.774 CoreMark/MHz with the caches over 10-cycle memory (CPI 1.15), 2.792 with single-cycle memory; 1.49 DMIPS/MHz (Dhrystone 2.1); Embench-IoT 1.0: 0.99 per MHz (0.80 with the caches); RV64: 2.422, 1.53 and 1.06 |
| **Software** | FreeRTOS V11.3.3 (its generic RISC-V port, unmodified): a self-checking demo of tasks, queues, semaphores, mutexes, software timers, the tick and an interrupt-driven UART |
| **ASIC** | SKY130: the RV64 chip (core, 1 KB caches, peripherals) at 95 MHz, DRC/LVS clean - its caches in RAM macros (`generate_ram`), 1.40 mm² and 82 mW, or in flip-flops, 1.61 mm² and 269 mW; the RV32 chip at 117.6 MHz; the pipeline alone at 135 MHz (RV32), 111 MHz (RV64) |
| **Verification** | 63 riscv-tests and 9 of ours (interrupts, an access fault, `fence.i`, reserved encodings, returns), 39 riscv-arch-tests, Spike trace comparison, 184 riscv-formal checks (92 with single-cycle memories, 92 with stalling memory), randomized cache tests, AXI protocol checkers and proofs of both bus masters, gate-level simulation of every netlist; RV64 through the same (90 tests, 56 arch tests, 218 formal checks) |

## Architecture

```mermaid
flowchart LR
    IF["IF\nfetch + branch prediction"] --> ID["ID\ndecode + register file"]
    ID --> EX["EX\nALU / branches / multiply, divide"]
    EX --> MEM["MEM\ndata cache + redirect"]
    MEM --> WB["WB\nwriteback"]
    WB -.forward.-> EX
    MEM -.forward.-> EX
    MEM -.redirect on mispredict.-> IF
```

The classic Harris & Harris pipeline, reworked for speed: branches are
predicted at fetch (a static rule plus per-branch 2-bit counters),
forwarding selects are computed a stage early and are one-hot, the
memories are addressed a cycle ahead, the multiplier is split over EX and
MEM, and the divider is iterative. Behind the pipeline, split L1 caches
share one bus to a slow main memory. Details in
[docs/architecture.md](docs/architecture.md).

## Quick start

```
git clone --recurse-submodules https://github.com/Yesmurat/Daedalus.git
cd Daedalus
sudo apt install verilator gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf \
    picolibc-riscv64-unknown-elf python3 python3-click yosys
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
| `make test` | riscv-tests (63) and ours (9: interrupts, an access fault, `fence.i`, reserved encodings, returns) in Verilator | seconds |
| `make rand-test` | the same from randomized initial state | seconds |
| `make stall-test` | the same with both memories stalling at random | seconds |
| `make cache-test` | the same through caches, in eight configurations; then the caches under random traffic | ~1 min |
| `make spike-check` | retirement trace vs. Spike (builds Spike first) | minutes |
| `make arch-test-check` | riscv-arch-test signatures vs. Spike | ~1 min |
| `make formal` | riscv-formal: 92 checks, twice: single-cycle and stalling memory | ~7 min |
| `make formal-axi` | proofs of the AXI4 and AXI4-Lite masters, any depth | ~30 s |
| `make mdu-test` | multiplier/divider vs. a C++ model | seconds |
| `make synth` / `synth-test` | Yosys synthesis / riscv-tests on its netlist | ~1 min |
| `make coremark-cache` / `cache-sweep` | CoreMark on the SoC with caches / against cache size and memory latency | ~1 min / ~4 min |
| `make coremark` | CoreMark with single-cycle memory (the pipeline alone) | ~40 s |
| `make dhrystone` / `dhrystone-cache` | Dhrystone 2.1: DMIPS/MHz, with single-cycle memory / with caches | ~4 s |
| `make embench` / `embench-cache` | Embench-IoT 1.0: its 19 programs and the score per MHz | ~6 s / ~8 s |
| `... XLEN=64` | most of the above for the RV64 core: `test`, `cache-test`, `spike-check`, `arch-test-check`, `formal`, `synth-test`, the benchmarks, `rtos-test`, `asic` | |
| `make rtos-test` | the FreeRTOS demo, with single-cycle memory and through the caches | ~10 s |
| `make asic` / `asic-test` | the pipeline: SKY130 RTL to GDSII / riscv-tests on the routed netlist (needs Docker) | ~10 min |
| `make chip-rtl-test` | the tests and FreeRTOS on the chip's RTL (`soc/chip.sv`) | seconds |
| `make chip` / `chip-signoff` / `chip-test` | the chip: RTL to GDSII / DRC and LVS / the tests and FreeRTOS on the routed netlist (needs Docker) | hours |

## Documentation

- [docs/architecture.md](docs/architecture.md) - the pipeline, the memory system, and why they're built that way
- [docs/integration.md](docs/integration.md) - the core's interfaces (AXI4, AXI4-Lite, interrupts) and how to build a system around it
- [docs/verification.md](docs/verification.md) - every check, how it works, and the bugs planted to prove it catches them
- [docs/asic.md](docs/asic.md) - the SKY130 flow, timing, sign-off checks
- [docs/performance.md](docs/performance.md) - CoreMark, Dhrystone and Embench-IoT, where the cycles go, each optimization step, what caches cost
- [rtl/cache/README.md](rtl/cache/README.md) - the caches, the memory bus and the memory model

## Repository layout

```
rtl/            the core: core.sv (the pipeline, riscv.sv, with its caches in rtl/cache/ and bus masters in rtl/bus/), datapath, control, pipeline registers, multiplier, divider
sim/            Verilator testbenches (RTL and netlists), latency-model main memory; sim/mdu/, sim/cache/ test the multiplier/divider and caches
tests/          vendored riscv-tests and riscv-arch-test (RV32 and RV64: I, M), our own tests, test environment
formal/         riscv-formal configuration and wrapper
synth/          generic Yosys synthesis, for the gate-level netlist check
soc/            around the core: the chip (chip.sv), the peripherals (UART, LEDs, timer), the simulated SoCs
bench/          the simulated SoC's runner; CoreMark, Dhrystone and their ports; Embench's board port; picolibc runtime
rtos/           FreeRTOS on the SoC: configuration, startup, console, demo, a minimal C library
asic/           SKY130 flow (OpenROAD-flow-scripts in Docker)
scripts/        hex conversion, Spike comparison, report formatting
vendor/         submodules: Spike, riscv-formal, SymbiYosys, the FreeRTOS kernel, Embench-IoT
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
Dhrystone 2.1 (no license; freely distributed by its author, see
[bench/dhrystone/README.md](bench/dhrystone/README.md)), and the submodules
(Spike BSD-3-Clause, riscv-formal and SymbiYosys ISC, FreeRTOS MIT,
Embench-IoT GPL-3.0).
