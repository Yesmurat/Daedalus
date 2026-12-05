# Daedalus

[![CI](https://github.com/Yesmurat/Daedalus/actions/workflows/ci.yml/badge.svg)](https://github.com/Yesmurat/Daedalus/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A 5-stage in-order RV32IM core written in SystemVerilog, checked against three
independent references: [riscv-tests](https://github.com/riscv-software-src/riscv-tests), [riscv-arch-test](https://github.com/riscv-non-isa/riscv-arch-test) and [Spike](https://github.com/riscv-software-src/riscv-isa-sim) - and formally verified against the ISA spec with [riscv-formal](https://github.com/YosysHQ/riscv-formal).

| | |
|---|---|
| **ISA** | RV32IM (base integer + hardware multiply/divide) |
| **Pipeline** | 5-stage pipeline (IF / ID / EX / MEM / WB), forwarding + load-use hazard stalling, branch prediction at fetch (static rule + per-branch 2-bit counters), mispredicts redirected from MEM, 2-cycle pipelined multiplier, 34-cycle iterative divider, register file in block RAM |
| **Privileged modes** | None - no CSRs, traps, or interrupts |
| **Misaligned accesses** | Not supported |
| **Verification** | `make test` (riscv-tests), `make rand-test` (riscv-tests from randomized initial state), `make spike-check` (Spike, retirement trace), `make arch-test-check` (riscv-arch-test, signature), `make formal` ([riscv-formal](#formal-verification): every RV32IM instruction against the spec, plus register, PC, ordering and liveness checks), `make mdu-test` (multiplier/divider against a reference model) |
| **Synthesis** | `make synth` ([Yosys](https://github.com/YosysHQ/yosys): generic + iCE40, ~1.6K LUT4s + 5 block RAMs), `make synth-test` (riscv-tests on the gate-level netlist), `make pnr` ([nextpnr](https://github.com/YosysHQ/nextpnr): 18.3 MHz on iCE40 UP5K, 47.2 MHz on HX8K) |
| **FPGA build** | [iCEBreaker](#running-on-an-fpga-icebreaker) (iCE40 UP5K): a small SoC (block RAM, UART, LEDs, timer) running demo C firmware at 16.875 MHz (PLL) - `make board` (bitstream), `make board-sim`, `make board-netlist-sim` |
| **ASIC** | [SkyWater SKY130](#asic-flow-skywater-sky130) with [OpenROAD-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts): RTL to a DRC/LVS-clean GDSII at 128 MHz, 0.40 mm² - `make asic`, `make asic-test` (riscv-tests on the routed netlist) |
| **Performance** | [CoreMark](#benchmark-coremark): 2.751 CoreMark/MHz (46.4 at the board's 16.875 MHz), CPI 1.16 - `make coremark` |
| **Toolchain** | [Verilator](https://verilator.org/) + a small C++ testbench, Yosys, nextpnr, IceStorm - no proprietary tools |

## Architecture

It's a classic 5-stage in-order pipeline from *Digital Design and Computer
Architecture: RISC-V Edition* (Harris & Harris) plus some extra logic for byte/halfword loads and stores (`loadext`, per-byte
`dmem` write enables) since the textbook version only really covers
word-sized accesses.

```mermaid
flowchart LR
    IF["IF\nfetch + branch prediction\n+ regfile read address"] --> ID["ID\ndecode + regfile data"]
    ID --> EX["EX\nALU / branch resolve / jump target"]
    EX --> MEM["MEM\ndata memory access + PC redirect"]
    MEM --> WB["WB\nregister writeback"]
    WB -.forward.-> EX
    MEM -.forward.-> EX
    MEM -.redirect + flush on mispredict / jalr.-> IF
```

The hazard unit forwards from MEM and WB into EX (`ForwardAE`/`ForwardBE`)
and stalls a cycle on load-use hazards - and likewise when an instruction
uses the result of a multiply, divide, `lui`, `jal` or `jalr` just ahead of
it, since MEM forwards only ALU results. A few things differ from the
textbook to get the clock up on an FPGA (see [Place and route](#place-and-route)):

- **Forwarding selects are computed in ID** and registered into ID/EX,
  so the register-number compares are off EX's critical path.
- **Branches are predicted at fetch** (`rtl/common/branch_predict.sv`).
  The instruction memory is addressed a cycle ahead, so the instruction in
  IF is already there while the next fetch address is chosen: IF decodes
  it, and a `jal`, or a branch predicted taken, sends fetch straight to its
  target - no bubble. Branches follow a static rule (backward taken, i.e.
  loops; forward not), corrected per branch by 256 2-bit counters in block
  RAM. EX checks the prediction, which travels with the instruction.
- **Mispredicts and `jalr` resolve in EX but redirect the PC from MEM**, a
  cycle later, to the target or back to PC+4: 3 cycles, as the wrong-path
  instructions in IF, ID and EX are flushed. (Before prediction, every
  taken branch and jump paid this.)
- **Flushes clear as little as possible**: a valid bit in IF/ID, and only
  the control fields of a bubble in ID/EX and EX/MEM.
- **The register file reads synchronously**, so it maps to block RAM. It's
  addressed from the instruction on the fetch bus, a cycle early, with two
  levels of write bypass. It isn't reset - x1-x31 power up undefined, which
  RISC-V allows.
- **Memories are addressed a cycle ahead**, so they can be block RAM too:
  instruction memory gets the PC the fetch register will hold next, and
  data memory is read and written from EX (`IMemAddr`, `DMemAddrE`, ...),
  so load data arrives in MEM as usual. Writing a store from EX is safe
  because the only thing that can still cancel it there is a redirect from
  MEM, which is already a register.
- **Multiply is pipelined over EX and MEM** (`rtl/common/multiplier.sv`):
  EX forms four 16x16 partial products (small, shallow multipliers in an
  ASIC, DSP blocks on an iCE40) and the sign correction for `mulh`/`mulhsu`;
  MEM adds them up. The result joins load data in MEM, so it takes the
  loads' path: written back from WB, and an instruction using it straight
  away stalls a cycle. One multiply can start every cycle.
- **Divide is iterative** (`rtl/common/divider.sv`): one quotient bit per
  cycle on the operands' magnitudes, signs restored at the end. A divide
  holds in EX for 34 cycles while fetch stalls and older instructions drain
  into MEM behind bubbles (`StallE`/`FlushM` in the hazard unit); a redirect
  from an older mispredicted branch aborts it. Its result also comes out in
  MEM.

## Repository layout

```
rtl/                        SystemVerilog: the core (riscv.sv) + its test top and memories
    - control/              controller, main/ALU decoders, hazard unit
    - pipeline_registers/   the five IF/ID/EX/MEM/WB pipeline registers
    - memory/               instruction/data memory, load extension
    - common/               reusable blocks (ALU, muxes, adder, regfile, ...)

sim/                        Verilator C++ testbench and build (RTL and gate-level netlist)

synth/                      Yosys synthesis flow (generic + iCE40) and its reports

soc/                        SoC around the core: memories, UART, LEDs, timer
    - sw/                   demo firmware (C) and its startup code/linker script

board/icebreaker/           iCEBreaker top, pins, board simulation, bitstream build

bench/                      CoreMark on the SoC, simulated, with cycle counters
    - coremark/             CoreMark's sources (Apache-2.0)
    - port/                 its port to the SoC

tests/
    - riscv-tests/          official riscv-tests rv32ui sources (BSD-3-Clause)
    - riscv-arch-test/      riscv-arch-test rv32i_m/I sources (BSD-3-Clause/Apache-2.0)
    - env/                  test environment (replaces upstream's CSR/trap-dependent version)

scripts/
    - elf2hex.py            ELF -> $readmemh hex images for imem/dmem
    - spike_diff.py         retirement-trace comparison against Spike
    - arch_test_diff.py     riscv-arch-test signature comparison against Spike
    - pnr_report.py         nextpnr timing/utilization report -> plain-text summary
    - asic_report.py        OpenROAD-flow-scripts metrics -> plain-text summary

formal/                     riscv-formal setup: checks config, wrapper around the core

asic/                       RTL to GDSII in SkyWater SKY130 (OpenROAD-flow-scripts, in Docker)

vendor/
    - spike/                Spike submodule (BSD-3-Clause)
    - riscv-formal/         riscv-formal submodule (ISC)
    - sby/                  SymbiYosys submodule, pinned to match Yosys 0.33 (ISC)
```

## Running the tests

Clone the repo (`--recurse-submodules` installs Spike; skip it if you don't care about `spike-check`):

```
git clone --recurse-submodules https://github.com/Yesmurat/Daedalus.git
cd Daedalus
```

Install [Verilator](https://verilator.org/), a `riscv64-unknown-elf-gcc`
toolchain targeting `-march=rv32im -mabi=ilp32`, and Python 3 (plus
[Yosys](https://github.com/YosysHQ/yosys),
[nextpnr-ice40](https://github.com/YosysHQ/nextpnr) and
[IceStorm](https://github.com/YosysHQ/icestorm) if you want to run
synthesis, place-and-route and the FPGA build).
On Debian/Ubuntu:

```
sudo apt install verilator gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf python3 yosys nextpnr-ice40 fpga-icestorm
```

Then just:

```
make test
```

That builds the Verilator sim once, assembles/links every vendored `rv32ui`
and `rv32um` test, converts each one to instruction/data memory hex images, and runs them
all against the core:

```
add          PASS (501 cycles)
addi         PASS (246 cycles)
and          PASS (601 cycles)
...
xor          PASS (604 cycles)
xori         PASS (226 cycles)
```

All 48 pass right now (40 base integer, 8 multiply/divide). `make test` exits non-zero on any failure, so it
plugs straight into CI (see `.github/workflows/ci.yml`).

### How the tests actually work

`tests/riscv-tests/isa/` is an unmodified copy of files from upstream
riscv-tests: the `rv32ui`/`rv64ui` test bodies plus `isa/macros/scalar/test_macros.h`, which defines the
target-agnostic macros (`TEST_RR_OP`, `TEST_LD_OP`, `TEST_BR2_OP_TAKEN`, the
bypass/hazard variants, etc.) that actually generate each test's checks. See
[tests/riscv-tests/README.md](tests/riscv-tests/README.md) for what got
vendored, what I left out and why, and license details.

The one thing that isn't upstream is the environment those tests run in.
Upstream's `env/p/riscv_test.h` reports pass/fail through `ecall`, caught by
an M-mode trap handler, which needs CSR and trap support this core doesn't
have. So `tests/env/riscv_test.h` implements the same macro API
(`RVTEST_CODE_BEGIN`/`END`, `RVTEST_PASS`/`FAIL`, ...) but signals completion
by writing to a fixed address instead (`SIGNATURE_ADDR`, `0x80002ffc`): `1`
means everything passed, `(testnum << 1) | 1` says which check failed.
`sim/sim_main.cpp` just watches the data-memory write bus for that store and
reports PASS/FAIL/TIMEOUT.

The test list (`TESTS` in both Makefiles) is derived straight from whatever's
sitting in `tests/riscv-tests/isa/rv32ui/`, so adding another upstream test
is just a matter of vendoring the file; nothing to hand-maintain.

Everything links starting at `0x80000000` (see `tests/env/link.ld`), the
usual RAM base for bare-metal RISC-V. The core's own reset vector matches
that by default. That's not how it always worked: I originally had
everything linked near address 0, which is fine for this core on its own
since it doesn't care about absolute addresses, but it isn't what a real
RISC-V memory map looks like. I moved it once I wanted to run the same
binaries through Spike (below) and it wouldn't load them.

### Debugging a failure

Pass `SIM_VCD=<path>` when running the simulator directly and it'll dump a
waveform:

```
SIM_VCD=/tmp/add.vcd sim/obj_dir/Vtop +TESTNAME=add \
    +IMEM=tests/build/add.imem.hex +DMEM=tests/build/add.dmem.hex
```

### Randomized initial state

Verilator starts every flip-flop and memory at zero by default, which can
hide a design quietly depending on that - and this core leaves a lot
unreset on purpose: the register file (it's block RAM) and most pipeline
datapath fields. `make rand-test` builds a second simulator
(`--x-initial unique`) where all of it starts random instead, a different
pattern per seed, and runs every riscv-test under seeds 1-3 (`RAND_SEEDS`
to change them):

```
seed 1: 48/48 PASS
seed 2: 48/48 PASS
seed 3: 48/48 PASS
```

It catches what `make test` can't: a register file that skipped writing x0
and relied on its RAM starting at zero to read x0 back as zero passes every
riscv-test, and fails every one here, on every seed. It runs in CI after
`make test`.

## Checking against Spike

Passing riscv-tests only tells you the specific values each test bothered to
check came out right. For more thorough verification, `make
spike-check` runs every test through the RISC-V reference simulator ([Spike](https://github.com/riscv-software-src/riscv-isa-sim))
too, and diffs its retirement trace against
the core's own, instruction by instruction:

```
add          MATCH (321 instructions)
addi         MATCH (155 instructions)
...
xor          MATCH (354 instructions)
xori         MATCH (131 instructions)
```

Spike itself is vendored as a submodule under `vendor/spike` rather
than assumed to be installed; `spike-check` builds it the first time it's
needed (`make spike` builds just Spike, if you want to do that ahead of
time). That build needs a C++ toolchain, `device-tree-compiler`, and
`autoconf`/`automake` (`sudo apt install device-tree-compiler autoconf
automake` on Debian/Ubuntu); if you skipped `--recurse-submodules` when
cloning, run `git submodule update --init` first.

`sim/sim_main.cpp` can dump its own trace via `SIM_TRACE=<path>`: one line
per register writeback, as `<pc> <rd> <value>`. `scripts/spike_diff.py` runs
`spike --isa=rv32im --log-commits` on the same ELF, filters its log down to
the same shape (dropping Spike's own boot stub and any instruction that
doesn't write a register), and walks both traces in lockstep, reporting the
first instruction where they disagree. I checked this actually catches
something by deliberately breaking `add` in the ALU and confirming it flags
the exact first divergent instruction rather than just going along with it.

It's still not part of `make test`/CI: building Spike from source takes a
couple of minutes and its own toolchain, more than seems worth it for CI on
every push.

## Checking against riscv-arch-test

`spike-check` diffs a retirement trace; [riscv-arch-test](https://github.com/riscv-non-isa/riscv-arch-test)
checks correctness a different way. Each test writes its results into a
`[begin_signature, end_signature)` memory region as it runs, and passing
means that region matches a reference dump byte for byte. `sim/sim_main.cpp`
shadows every data-memory write into that range and dumps it once
`tests/env/model_test.h`'s `RVMODEL_HALT` signals the test is done, and
`scripts/arch_test_diff.py` diffs it against Spike's own `+signature=`
output for the identical binary - the same vendored Spike build
`spike-check` already needs, so there's nothing extra to install.

`make arch-test-check` runs this over riscv-arch-test's base integer and M
suites (39 tests), which are broader and more exhaustively generated per
instruction than riscv-tests:

```
add-01       MATCH (590 words)
addi-01      MATCH (563 words)
...
xor-01       MATCH (590 words)
xori-01      MATCH (568 words)
```

Same deliberate-bug check as spike-check confirms it's actually catching
things: breaking `xor` in the ALU gets flagged at the exact word it should
corrupt. Only `rv32i_m/I` and `rv32i_m/M` are vendored - see
[tests/riscv-arch-test/README.md](tests/riscv-arch-test/README.md) for
scope, what's left out and why, and why it's pinned to an older,
lighter-weight version of the framework.

## Formal verification

The test suites check the programs someone wrote. `make formal` uses
[riscv-formal](https://github.com/YosysHQ/riscv-formal) to prove the core
correct for *every* program and every memory content, up to 25 cycles
from reset:

```
causal_ch0               PASS       9s
...
insn_jalr_ch0            PASS      10s
...
reg_ch0                  PASS     131s
unique_ch0               PASS      10s
53 passed, 0 failed
```

Built with `RISCV_FORMAL` defined, the core reports each instruction as it
retires through riscv-formal's trace port (RVFI, at the end of
`rtl/datapath.sv`): the instruction, the register values it read, what it
wrote, its PC and next PC, its memory access. It reports what the core
actually did - operands after forwarding, the next PC as the core worked it
out - and the checks hold that against the spec:

- **45 instruction checks**, one per RV32IM instruction (all but `fence`,
  `ecall`, `ebreak`): given the values the core says it read, did it write
  what the spec says, go where the spec says, access the memory the spec
  says?
- **`reg`**: every register read returns the last value written to it -
  this is what checks forwarding, the load-use stall and the register
  file's bypass.
- **`pc_fwd` / `pc_bwd`**: each instruction starts where the one before it
  said execution would go next - branch prediction and mispredict recovery.
- **`unique`, `causal`, `causal_mem`**: each instruction retires once, in
  order, and nothing reads a register or memory before an earlier
  instruction has written it.
- **`liveness`, `hang`**: the pipeline never deadlocks.

The instruction and data buses are left to the solver - they can carry any
value on any cycle - and state the reset doesn't set (register file,
branch predictor, pipeline data registers) starts arbitrary: a predictor in
any state must never change what the core computes. The trace port isn't
there in any other build, so synthesis and Fmax are unaffected.

Where the spec says an instruction traps, the core, which has no traps,
can't pass, so `formal/wrapper.sv` assumes software never does it: loads
and stores not aligned to their size, and jumps or branches to an address
that isn't a multiple of 4 - misaligned accesses are listed as unsupported
at the top. That's the only constraint on what the core is given.

**Multiply and divide.** No solver can reason about 32-bit multiplication
and division in practical time, so - riscv-formal's standard approach -
formal builds define `RISCV_FORMAL_ALTOPS`, and the multiplier and divider
compute stand-in functions instead (rs1 + or - rs2, XORed with a constant
per instruction). That proves everything around them: operands after
forwarding, the stalls, the divider's start, hand-off and abort, the
result reaching the right register. The divider also counts 3 steps
instead of 32 there, so a divide can finish inside the 25-cycle proofs;
its state machine is otherwise the same. The arithmetic itself, and the
real 34-cycle latency, are checked by `make mdu-test`: the multiplier and
divider against a C++ model of the ISA, every pairing of edge values
(0, +-1, `0x80000000`, `0x7fffffff`, ...) and 200,000 random operand pairs
by default - plus the riscv-tests, riscv-arch-test and Spike runs above.

**What it found:** `jalr` didn't clear bit 0 of its target, which the ISA
requires. Fetch ignores the low address bits, so the right instruction
still arrived, but the PC kept the odd value and every PC+4, branch target
and return address after it was off by one. No test hit it: compilers
practically never generate an odd `jalr` target. The first run failed 8
checks on it; the fix is one gate.

**Does it catch bugs?** Each of these, put in by hand, fails the check you'd
expect, and only that:

| Bug put in | Caught by |
|---|---|
| WB-to-EX forwarding for rs1 removed | `reg` |
| The `jal` result stall reverted (wrong value forwarded from MEM) | `reg` |
| Register-file write bypass removed | `reg` |
| Mispredicted branches always recovering to the target | `pc_fwd` |
| A deadlock: the stall bubble keeping its `ResultSrc`, so `lw x5, 0(x5)` stalls forever | `hang`, `liveness` |
| `add` wrong for one combination of two operand bits | `insn_add`, `insn_addi` |
| The divider releasing a cycle before its result is registered | `insn_div`, `insn_divu`, `insn_rem`, `insn_remu` |
| No bubbles into MEM while a divide holds EX | the four divide checks, `pc_fwd`, `reg` |
| A divide on a mispredicted path still starting | `pc_fwd` |
| Multiplies and divides without their result stall | all 8 M instruction checks |
| The multiplier's result a cycle late | the 4 multiply checks |

And `make mdu-test` fails, naming the operands, if the remainder takes the
divisor's sign instead of the dividend's, or `mulh` tests the wrong bit
for its sign correction.

It's bounded model checking: a proof up to 25 cycles, not for every length
of run. About 20 instructions can retire ahead of the one checked, against
the 4 the pipeline can make interact, which leaves a wide margin (the
base-integer core's checks also passed at 30). The full run takes a little
over two minutes on 16 cores - the `reg` check is most of it, and its cost
roughly triples every 5 cycles of depth - and runs in CI.

Tooling, all open source: riscv-formal and
[SymbiYosys](https://github.com/YosysHQ/sby) as submodules
(`git submodule update --init vendor/riscv-formal vendor/sby`), sby pinned
to the release matching apt's Yosys 0.33 and run straight from its source
(it needs Python's `click`: `sudo apt install python3-click`). The engine is
ABC's `bmc3`, which ships with Yosys. Ubuntu's `boolector` package is a
2012 release too old for Yosys's SMT front end, and Z3 took over 10 minutes
on a single check that ABC does in seconds.

When a check fails, `make -C formal trace C=<check>` turns ABC's
counterexample into a waveform (`.../checks/<check>/engine_0/trace.vcd`),
replayed in Yosys's simulator.

## Synthesis

`make synth` runs the core through [Yosys](https://github.com/YosysHQ/yosys)
twice: a technology-independent `synth` for generic gate/flip-flop counts,
and `synth_ice40` for real numbers on a Lattice iCE40 FPGA. Only `riscv`
(the core) is synthesized here; the memories become block RAM in the
[FPGA build](#running-on-an-fpga-icebreaker). Reports land in
`synth/build/{generic,ice40}.stat`, full logs next to them.

With Yosys 0.33 (what Ubuntu 24.04 and CI ship):

| | iCE40 | Generic |
|---|---|---|
| Logic | 2642 `SB_LUT4` + 479 `SB_CARRY` | 15252 gates (3767 of them `$_MUX_`) |
| Flip-flops | 906 | 2588 |
| Block RAM | 5 `SB_RAM40_4K` (the register file, the branch predictor's counters) | - |
| DSP | 4 `SB_MAC16` (the multiplier's partial products) | - |

The generic flow has no RAM or multipliers to map to, so there the register
file shows up as 1024 of those flip-flops, the predictor's counters as 512,
and the multiplier as plain gates - most of the growth from the base
integer core's 6821. On iCE40 the register file is four block RAMs (two per
read port), the counters one, and the four 16x16 partial products four DSP
blocks (`synth_ice40 -dsp`, as on the UP5K; the HX8K has none, see below).

The flow fails outright, rather than just logging, on combinational loops,
multiple or missing drivers, or an inferred latch.

`make synth-test` then checks synthesis didn't change behaviour: it builds
the same Verilator testbench around Yosys's flattened gate-level netlist
(behind `sim/netlist_wrapper.sv`, which puts back the `RESET_VECTOR`
parameter that flattening removes) and runs every riscv-test on it. All 40
pass with cycle counts identical to `make test`. I checked it's actually
running the netlist by breaking a single XOR gate in the hazard unit's
register compare by hand: every test failed. Both `synth` and `synth-test`
run in CI, and the area numbers go to the job summary.

### Place and route

`make pnr` places and routes the core with
[nextpnr-ice40](https://github.com/YosysHQ/nextpnr) on two devices: the
iCE40 UP5K (the chip on iCEBreaker/UPduino-style boards) and the faster
HX8K. The summary lands in `synth/build/pnr.stat`, full logs next to it.

The core can't be placed bare - its 338 I/O bits are more than any iCE40
package has pins - so `synth/pnr_harness.sv` wraps it in registers that
need just four: a shift chain feeds both read-data buses, and every output
is registered and XOR-reduced into one pin so none of the logic gets
optimized away. That makes the number the core's own
register-to-register speed - and since the core addresses its memories a
cycle ahead, also close to its speed with block-RAM memories: the harness
registers the addresses and supplies the read data from flops, as block
RAM would. The real SoC's number is under
[Running on an FPGA](#running-on-an-fpga-icebreaker).

With nextpnr 0.6 and Yosys 0.33 (Ubuntu 24.04 / CI), seed 1:

| | UP5K (`sg48`) | HX8K (`ct256`) |
|---|---|---|
| Fmax | 17.8 MHz | 43.3 MHz |
| Logic cells | 3395 / 5280 (64%) | 6094 / 7680 (79%) |
| Block RAM | 5 / 30 | 5 / 32 |
| DSP | 4 / 8 | - (none on the chip) |
| Critical path | 56.2 ns, 57% routing | 23.1 ns, 61% routing |

The critical path is EX on both: the WB result through the forwarding and
operand muxes into the ALU and on to EX/MEM - not the multiplier, whose
work is split over EX and MEM. The two are synthesized separately: the
UP5K's multiplier goes onto its DSP blocks, while the HX8K, which has none,
builds it from logic - most of its extra logic cells. Logic-cell counts
include about 350 flip-flops of harness.

It started at 15.7 MHz (UP5K) and 41.2 MHz (HX8K), limited by branch
resolution: forwarding compare, 32-bit branch compare, then the PC redirect
and a flush that cleared ~300 flip-flops, all in one cycle. The four
changes listed under [Architecture](#architecture), each verified against
every check above, took it to 21.0 / 54.1 MHz; addressing the memories a
cycle ahead for block RAM then gave some of that back. Median Fmax over
seeds 1-3 after each:

| Change | UP5K | HX8K | Logic cells | Cycles (riscv-tests) |
|---|---|---|---|---|
| Starting point | 15.7 MHz | 40.8 MHz | 4708 | 14337 |
| Valid-bit flushes | 17.0 | 43.5 | 4716 | same |
| Forwarding precomputed in ID | 17.6 | 44.3 | 4819 | same |
| Register file in block RAM | 19.4 | 48.3 | 2175 | same |
| Redirect from MEM | 21.0 | 54.1 | 2185 | 14862 (+3.7%) |
| Memories addressed a cycle ahead | 18.9 | 49.1 | 2456 | same |
| Branch prediction at fetch (static) | 18.3 | 46.8 | 2572 | 14774 (-0.6%) |
| Per-branch counters | 18.1 | 47.4 | 2493 | same |
| M extension (RV32IM) | 17.2 | 43.3 | 3395 (HX8K: 6094) | same for the RV32I tests |

Only the redirect costs cycles - one more per taken branch or jump, +3.7%
over riscv-tests (up to +12% on the jump-heavy `jalr` test). Net of that,
it's worth about +4% (UP5K) and +8% (HX8K) in throughput on its own, and
the first four together +29% (UP5K) and +28% (HX8K). The memory interface
change costs about 10%: the ALU result on the critical path now also
addresses data memory. That's the price of memories that are real block
RAM. (The board build clocks it at 16.875 MHz - see
[below](#running-on-an-fpga-icebreaker).)

Branch prediction is about cycles, not Fmax - riscv-tests are too short to
show it, but it takes CoreMark from 0.819 to 1.064 CoreMark/MHz (+30%; see
[Benchmark](#benchmark-coremark)) for 2-4% of Fmax. Over 8 seeds the
medians are UP5K 18.9 -> 18.2 MHz and HX8K 48.9 -> 47.8 MHz, so throughput
is up about 25%. The counters cost no measurable Fmax over the static rule
alone.

The M extension costs 5% (UP5K) and 9% (HX8K) of Fmax - the critical path
is still the ALU's, but there's more to place around it, and on the HX8K
the multiplier is built from logic - against 2.6x the CoreMark/MHz: about
2.4x the throughput.

Fmax moves by roughly ±5% with the placer's seed, so the flow pins one
(`PNR_SEED`, default 1) - the same sources give the same numbers every run,
and a change in Fmax means the design changed. It runs in CI as a report
(the summary goes to the job summary), never as a pass/fail gate.

## Running on an FPGA (iCEBreaker)

`soc/soc.sv` wraps the core in a minimal system-on-chip, and
`board/icebreaker/` builds it for the
[iCEBreaker](https://github.com/icebreaker-fpga) (iCE40 UP5K), clocked at
16.875 MHz by the FPGA's PLL from the board's 12 MHz oscillator:

| Address | |
|---|---|
| `0x8000_0000` | instruction memory, 4 KB of block RAM (code; the reset vector) |
| `0x8001_0000` | data memory, 4 KB of block RAM (constants, data, stack); the first 16 bytes are left unused (see below) |
| `0x4000_0000` | LEDs: LED1-5 on the PMOD2 snap-off board, plus the red/green LEDs |
| `0x4000_0004` | UART transmitter, 115200 baud 8N1, over the board's USB serial port |
| `0x4000_0008` | timer: clock cycles since reset |
| `0x4000_000C` | the clock frequency, so firmware can time itself |

The demo firmware (`soc/sw/main.c`, plain C with its own startup code)
greets over the UART, then counts once a second in binary on LED1-5,
toggling the green LED with each count. It's linked for the map above,
converted to hex with `scripts/elf2hex.py`, and baked into the block RAM at
synthesis. Reset waits for the PLL to lock, then for a short power-on
counter; the user button resets too.

```
make board-sim            # the board build simulated from RTL (~10 s)
make board                # the bitstream: board/icebreaker/build/icebreaker.bin
make board-netlist-sim    # simulated again from the synthesized netlist (~3 min)
```

The simulations can't model the PLL itself - Yosys's iCE40 cell library has
it only as an empty black box - so `board/icebreaker/pll_model.sv` stands
in for it: the testbench clocks the design once per 16.875 MHz cycle and
keeps time in those cycles, and the model's lock signal rises after a few
cycles, so the reset sequence that waits for it runs too.

Both simulations play the host and the LEDs: the testbench decodes the UART
line and watches the pins, and checks the greeting arrives and the count
steps a second apart:

```
Hello from Daedalus - RV32IM on an iCE40!
[  1.004 s] LED1-5 = 00001 ( 1)  red off  green on
[  2.004 s] LED1-5 = 00010 ( 2)  red off  green off

PASS: greeting received, LED count reached 2 at 1 s intervals
```

`board-netlist-sim` runs that on Yosys's synthesized iCE40 netlist - the
mapped LUTs, flops and block RAMs, firmware included, that nextpnr places -
using Yosys's own cell models. It needs two workarounds, both in
`board/icebreaker/Makefile`: short generated names for the netlist's
internals (Verilator hits an internal error on the longest flattened ones),
and the cell models' default input values switched off, since Verilator
otherwise drives them onto whatever net the input connects to. The first
attempt showed exactly that: `BTN_N` stuck low, so the button held the
whole SoC in reset. The netlist instantiates the real PLL cell; the model
stands in for it there too.

The PLL settings live in `board/icebreaker/icebreaker_top.sv` (from
`icepll`). nextpnr derives the clock it must meet from them, given the
12 MHz input in `icebreaker.pcf`, so the build fails if the design can't
make the clock it's actually given. With nextpnr 0.6, seed 1, it makes
18.2 MHz, using 3247 of 5280 logic cells (61%), 21 of 30 block RAMs (4 for
the register file, 1 for the branch predictor, 8 each for the memories)
and 4 of 8 DSP blocks (the multiplier). The critical path is the ALU result
addressing data memory, and picking which of its four block-RAM banks to
write.

The SoC first ran at the board's plain 12 MHz, with an Fmax of 15.5 MHz.
Its critical path ran on past the ALU result: deciding from the address's
top bits - the last to come out of the adder - whether a store went to a
peripheral or to DMEM, and from that the write enables of both. Two changes
took that decision off the path:

- **Peripherals decode a cycle late.** The access is registered as it
  leaves EX, and decoded from there, so a peripheral store takes effect a
  cycle later. A load straight after it still sees it: the load's data is
  picked in MEM, a cycle after its EX, by which time the store has landed.
- **Every store writes DMEM**, peripheral ones included, so DMEM's write
  enable doesn't wait for the decode. DMEM decodes only the low address
  bits, so a peripheral store lands in its first 16 bytes, which
  `soc/sw/link.ld` leaves unused.

Registering peripheral writes alone gave 16.4 MHz, since DMEM's write enable
still decoded the address; with both, 17.4-17.8 MHz across seeds, and the
PLL ran it at 17.25 MHz, the fastest PLL setting under that with margin.
(A 1 KB DMEM - one block-RAM bank, no bank select - would add about 5%
more.) Adding the M extension made the design bigger and placement
tighter: 17.25 MHz still closed, but by 0.03% on the fixed seed, so the PLL
stepped down a setting to 16.875 MHz, which every seed tried makes with
5-9% to spare (17.8-18.4 MHz).

To flash it, with the board plugged in: `iceprog
board/icebreaker/build/icebreaker.bin` (from WSL2, attach the board's USB
device with [usbipd-win](https://github.com/dorssel/usbipd-win) first), then
open the serial port at 115200 baud. CI builds the bitstream on every push
and uploads it as the `icebreaker-bitstream` artifact. It hasn't been run on
real hardware yet - everything above is simulation and nextpnr's timing
analysis.

## ASIC flow (SkyWater SKY130)

`make asic` takes the core from RTL to GDSII in
[SkyWater SKY130](https://github.com/google/skywater-pdk), an open 130 nm
process, with
[OpenROAD-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts)
(ORFS): Yosys synthesis onto the `sky130hd` standard cells, then OpenROAD's
floorplan, placement, clock tree, routing and timing repair, and KLayout
for the final GDS and the sign-off checks. ORFS runs in Docker - its image
pinned by digest, plus KLayout, which it doesn't ship (`asic/Dockerfile`) -
so Docker is the only thing to install.

```
make asic                 # RTL -> GDSII, then the summary below (~10 min)
make -C asic drc lvs      # sign-off checks on the GDS (~2 min each)
make asic-test            # riscv-tests on the routed netlist
```

As with `make pnr`, it's the core alone, as a hard macro: its memory buses
are pins, the register file and the branch predictor's table are
flip-flops, and the multiplier and divider are standard-cell logic.

```
================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                    =
=                                                              =
=  Clock target:   7.8 ns (128.2 MHz)                          =
=  Timing:         setup slack +0.05 ns, hold slack +0.36 ns   =
=  Fmax:           129.0 MHz                                   =
=  Cells:          21819 standard cells, 2588 flip-flops       =
=  Cell area:      186,937 um^2 in 396,256 um^2 of core (47%)  =
=  Power:          37.3 mW (default activity)                  =
=  DRC:            clean                                       =
=  LVS:            netlists match                              =
================================================================
```

The die is 0.63 x 0.63 mm. About 80% of the power goes to the 2588
flip-flops and the clock tree that drives them - about 1500 of the
flip-flops are the register file and the predictor's table, which a real
chip would put in SRAM. The M extension took the core from 14,387 cells on
0.28 mm² (RV32I) to 21,819 on 0.40 mm²: the multiplier's partial products
and adders are most of it.

![The routed core](asic/layout.webp)

**Speed.** ORFS works only as hard as the clock it's given
(`CLOCK_PERIOD=<ns>`): asked for less than the design can do, it stops once
timing is met. A sweep, each point a full run:

| Clock asked for | Setup slack after routing | Reached |
|---|---|---|
| 10 ns | +0.17 ns | met |
| 8 ns | -0.04 ns | 124 MHz |
| 7.5 ns | -0.05 ns | 132 MHz |
| 7 ns | -0.11 ns | 141 MHz |
| 6 ns | -0.93 ns | 144 MHz |
| **7.5 ns, 0.15 ns margin** | **+0.10 ns** | **met: 135 MHz** |
| 7.2 ns, 0.15 ns margin | -0.10 ns | 137 MHz |

Every target first missed by a few tens of picoseconds: timing repair
stopped at zero slack, and detailed routing took a little back. Telling it
to aim 0.15 ns past zero (`SETUP_SLACK_MARGIN` in `asic/config.mk`) closed
7.5 ns for the RV32I core.

The RV32IM core is half as big again, and at 7.5 ns missed by 0.24 ns,
whatever the flow was given:

| RV32IM, clock asked for | Setup slack after routing | Reached |
|---|---|---|
| 7.5 ns, 0.15 ns margin | -0.24 ns | 129 MHz |
| 7.5 ns, 0.3 ns margin | -0.25 ns | 129 MHz |
| 7.5 ns, denser placement (55% utilization) | -0.23 ns | 129 MHz |
| 7.5 ns, both | -0.15 ns | 131 MHz |
| **7.8 ns, 0.15 ns margin** | **+0.05 ns** | **met: 129 MHz** |

So 7.8 ns (128 MHz) is the default now. The critical path is still the
FPGA's, not the multiplier: the WB result through the forwarding mux and
the ALU's adder to the data memory address pin, which has to leave a fifth
of the cycle for the SRAM (`asic/constraint.sdc`) - with more cells around
it, the wires got longer.

**Checks.** Each one was also given a deliberate fault, to see that it
can fail:

- **DRC** (KLayout, ORFS's sky130hd deck): clean. The deck checks the metal
  and via layers and the manufacturing grid; the front-end rules are off, as
  the standard cells come pre-verified. A met1 spacing violation added to
  the GDS was caught (`m1.2`).
- **LVS** (KLayout): the GDS's transistors match the routed netlist.
  Cross-wiring two gates in the netlist made it fail.
- **Equivalence** (run by ORFS): the netlist after resizing and after
  routing is logically identical to the synthesized one. Antenna checks
  find no violations after the router's diode insertion.
- **Gate-level simulation** (`make asic-test`): the routed netlist, with
  simulation models Yosys builds from the cells' Liberty file, runs all 48
  riscv-tests, M included, in the same testbench as `make test`, with
  identical cycle counts. Flipping one XOR gate in the netlist's PC+4 adder
  failed 3 tests. Flipping one in the branch predictor failed none - only
  the cycle counts changed, as formal verification says it must.

The predictor's table had an `initial` block zeroing it, for the FPGA. ASIC
flip-flops have no power-up value, so synthesis drops it, and the table
starts with whatever it holds - which formal verification already showed
can't affect results.

What it isn't, yet: timing is the typical corner only (25 °C, 1.8 V), and
power uses ORFS's default switching activity rather than a simulated one.
ORFS's KLayout decks aren't the full SKY130 sign-off set that shuttle
tapeouts run (Magic DRC and Netgen LVS on the complete PDK); and the
memories, as SRAM macros, are the step to a complete block. It's not in
CI: the image is 7 GB and a run takes about ten minutes.

## Benchmark (CoreMark)

`make coremark` runs [CoreMark](https://github.com/eembc/coremark) on the
SoC in Verilator (~40 s):

```
Correct operation validated. See README.md for run and reporting rules.

PASS: 600 iterations in 218128404 cycles
CoreMark/MHz: 2.751
CoreMark:     46.42 at 16.875 MHz
```

It's the iCEBreaker build's SoC, clocked at the same 16.875 MHz but with
bigger memories (32 KB IMEM, 16 KB DMEM): CoreMark's code doesn't fit the
UP5K's block RAM. The memories are the same single-cycle RAM either way,
so the cycle count is what the core would do on the board. CoreMark itself
is unmodified (`bench/coremark/`); the port (`bench/port/`) times it with
the SoC's cycle timer and prints through its UART. It's built with GCC 13
at `-O2 -march=rv32im`, and runs the 10 s (simulated) CoreMark requires for
a valid result, iteration count chosen by CoreMark itself. CoreMark is
printed with whole numbers only - formatting floating point would need
libm, which the bare-metal toolchain lacks - so the testbench works out the
exact score from the cycle and iteration counts it reports.

The testbench also counts pipeline events (through `bench/bench_top.sv`,
which watches the core's signals without changing it), and breaks the
whole run down:

| Cycles went to | Share |
|---|---|
| instructions (1 cycle each) | 86.2% |
| load-use stalls (1 cycle each) | 8.2% |
| mispredicted branches (3 cycles each) | 3.8% |
| `jalr` (3 cycles each) | 1.8% |
| divides (33 stall cycles each) | 0.0% |

CPI 1.16, with 92% of branches predicted right. "Load-use" counts any
instruction that has to wait a cycle for the one ahead of it, whose result
comes out of MEM - loads, and now multiplies, which are the bulk of the
rise from 2.2%. Divides are rare: about 90 in the whole run.

Each step was measured this way:

| | CoreMark/MHz | CPI | Branches predicted right |
|---|---|---|---|
| RV32I, no prediction: every taken branch and jump redirected from MEM | 0.819 | 1.64 | - (62% taken) |
| Static rule at fetch: backward taken, forward not, `jal` taken | 1.049 | 1.28 | 75.1% |
| + per-branch 2-bit counters | 1.064 | 1.26 | 77.4% |
| **+ M extension (RV32IM)** | **2.751** | **1.16** | **92.0%** |

Without prediction, taken branches alone took 31% of the cycles. The static
rule fits CoreMark well: backward branches are taken 85% of the time. The
counters added little on RV32I, and profiling mispredicts per branch said
why: 90% of what was left were two branches in libgcc's `__mulsi3`, the
software multiply RV32I needs - one ending its loop, the other testing a
bit of the multiplier on every iteration, data no predictor can learn.
`__mulsi3` was most of the run, in fact: about 30 million iterations of
its loop of up to 6 instructions. Hardware multiply removed all of it:
2.6x the CoreMark/MHz, and the branches that are left are predictable
ones.

## Background

I originally built and verified this back in Summer 2025 using Questa, but I
lost the test programs I wrote back then. So I rebuilt verification from
scratch: instead of hand-rolling new tests, I wired up the actual upstream
`rv32ui` test sources to run under a small Verilator C++ testbench, then
layered Spike and riscv-arch-test comparisons on top once that was solid.

## License

My own code here is MIT (see [LICENSE](LICENSE)). The vendored test sources
under `tests/riscv-tests/` are BSD-3-Clause (The Regents of the University of
California); see [tests/riscv-tests/LICENSE](tests/riscv-tests/LICENSE). The
vendored sources under `tests/riscv-arch-test/` are BSD-3-Clause/Apache-2.0
(RISC-V International); see
[tests/riscv-arch-test/COPYING.BSD](tests/riscv-arch-test/COPYING.BSD) and
[tests/riscv-arch-test/COPYING.APACHE](tests/riscv-arch-test/COPYING.APACHE).
