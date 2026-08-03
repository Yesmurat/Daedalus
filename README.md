# Daedalus

[![CI](https://github.com/Yesmurat/Daedalus/actions/workflows/ci.yml/badge.svg)](https://github.com/Yesmurat/Daedalus/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A 5-stage in-order RV32I core in SystemVerilog, cross-checked against three
independent references: [riscv-tests](https://github.com/riscv-software-src/riscv-tests),
[Spike](https://github.com/riscv-software-src/riscv-isa-sim), and
[riscv-arch-test](https://github.com/riscv-non-isa/riscv-arch-test).

| | |
|---|---|
| **ISA** | RV32I - base integer only |
| **Pipeline** | 5-stage in-order (IF / ID / EX / MEM / WB), forwarding + load-use hazard stalling |
| **Privileged modes** | None - no CSRs, traps, or interrupts |
| **Misaligned accesses** | Not supported |
| **Verification** | `make test` (riscv-tests), `make spike-check` (Spike, retirement trace), `make arch-test-check` (riscv-arch-test, signature) |
| **Toolchain** | [Verilator](https://verilator.org/) + a small C++ testbench - no proprietary tools |

## Architecture

It's the classic 5-stage in-order pipeline from *Digital Design and Computer
Architecture: RISC-V Edition* (Harris & Harris) - IF, ID, EX, MEM, WB - plus
some extra logic for byte/halfword loads and stores (`load_extend`, per-byte
`data_mem` write enables) since the textbook version only really covers
word-sized accesses.

```mermaid
flowchart LR
    IF["IF\nfetch"] --> ID["ID\ndecode + regfile read"]
    ID --> EX["EX\nALU / branch / jump target"]
    EX --> MEM["MEM\ndata memory access"]
    MEM --> WB["WB\nregister writeback"]
    WB -.forward.-> EX
    MEM -.forward.-> EX
    EX -.flush on taken branch/jump.-> ID
    EX -.flush.-> IF
```

The hazard unit forwards from MEM and WB into EX (`ForwardAE`/`ForwardBE`),
stalls a cycle on load-use hazards, and flushes IF/ID when a branch or jump
is taken.

## Repository layout

```
rtl/                        synthesizable SystemVerilog (core + memories)
    - control/              controller, main/ALU decoders, hazard unit
    - pipeline_registers/   the five IF/ID/EX/MEM/WB pipeline registers
    - memory/               instruction/data memory, load extension
    - common/               small reusable blocks (ALU, muxes, adder regfile, ...)

sim/                        Verilator C++ testbench and build

tests/
    - riscv-tests/          official riscv-tests rv32ui sources (BSD-3-Clause)
    - riscv-arch-test/      riscv-arch-test rv32i_m/I sources (BSD-3-Clause/Apache-2.0, see below)
    - env/                  test environment (replaces upstream's CSR/trap-dependent one - see below)

scripts/
    elf2hex.py              (ELF -> $readmemh hex) and spike_diff.py (golden-model comparison, see below)

vendor/
    - spike/                Spike submodule (BSD-3-Clause, see below)
```

## Running the tests

Clone the repo (`--recurse-submodules` pulls in vendored Spike - see below;
skip it if you don't care about `spike-check`):

```
git clone --recurse-submodules https://github.com/Yesmurat/Daedalus.git
cd Daedalus
```

Install [Verilator](https://verilator.org/), a `riscv64-unknown-elf-gcc`
toolchain targeting `-march=rv32i -mabi=ilp32`, and Python 3.
On Debian/Ubuntu:

```
sudo apt install verilator gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf python3
```

Then just:

```
make test
```

That builds the Verilator sim once, assembles/links every vendored `rv32ui`
test, converts each one to instruction/data memory hex images, and runs them
all against the core:

```
add          PASS (485 cycles)
addi         PASS (239 cycles)
and          PASS (585 cycles)
...
xor          PASS (588 cycles)
xori         PASS (219 cycles)
```

All 40 pass right now. `make test` exits non-zero on any failure, so it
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
an M-mode trap handler - which needs CSR and trap support this core doesn't
have. So `tests/env/riscv_test.h` implements the same macro API
(`RVTEST_CODE_BEGIN`/`END`, `RVTEST_PASS`/`FAIL`, ...) but signals completion
by writing to a fixed address instead (`SIGNATURE_ADDR`, `0x80002ffc`): `1`
means everything passed, `(testnum << 1) | 1` says which check failed.
`sim/sim_main.cpp` just watches the data-memory write bus for that store and
reports PASS/FAIL/TIMEOUT.

The test list (`TESTS` in both Makefiles) is derived straight from whatever's
sitting in `tests/riscv-tests/isa/rv32ui/`, so adding another upstream test
is just a matter of vendoring the file - nothing to hand-maintain.

Everything links starting at `0x80000000` (see `tests/env/link.ld`), the
usual RAM base for bare-metal RISC-V. The core's own reset vector matches
that by default. It didn't use to work this way - I originally had everything linked near address 0,
which is fine for this core on its own since it doesn't care about absolute
addresses, but it isn't what a real RISC-V memory map looks like. I moved it
once I wanted to run the same binaries through Spike (below) and it
wouldn't load them.

### Debugging a failure

Pass `SIM_VCD=<path>` when running the simulator directly and it'll dump a
waveform:

```
SIM_VCD=/tmp/add.vcd sim/obj_dir/Vtop +TESTNAME=add \
    +IMEM=tests/build/add.imem.hex +DMEM=tests/build/add.dmem.hex
```

## Checking against Spike

Passing riscv-tests only tells you the specific values each test bothered to
check came out right. For something closer to real verification, `make
spike-check` runs every test through [Spike](https://github.com/riscv-software-src/riscv-isa-sim)
(the RISC-V reference simulator) too, and diffs its retirement trace against
the core's own, instruction by instruction:

```
add          MATCH (321 instructions)
addi         MATCH (155 instructions)
...
xor          MATCH (354 instructions)
xori         MATCH (131 instructions)
```

Spike itself is vendored as a submodule under `vendor/spike` rather
than assumed to be installed - `spike-check` builds it the first time it's
needed (`make spike` builds just Spike, if you want to do that ahead of
time). That build needs a C++ toolchain, `device-tree-compiler`, and
`autoconf`/`automake` (`sudo apt install device-tree-compiler autoconf
automake` on Debian/Ubuntu); if you skipped `--recurse-submodules` when
cloning, run `git submodule update --init` first.

`sim/sim_main.cpp` can dump its own trace via `SIM_TRACE=<path>` - one line
per register writeback, as `<pc> <rd> <value>`. `scripts/spike_diff.py` runs
`spike --isa=rv32i --log-commits` on the same ELF, filters its log down to
the same shape (dropping Spike's own boot stub and any instruction that
doesn't write a register), and walks both traces in lockstep, reporting the
first instruction where they disagree. I checked this actually catches
something by deliberately breaking `add` in the ALU and confirming it flags
the exact first divergent instruction rather than just going along with it.

It's still not part of `make test`/CI - building Spike from source takes a
couple of minutes and its own toolchain, more than seems worth it for CI on
every push.

## Checking against riscv-arch-test

`make arch-test-check` runs the same idea against
[riscv-arch-test](https://github.com/riscv-non-isa/riscv-arch-test)'s base
integer suite instead of riscv-tests - broader, more exhaustively generated
per-instruction coverage, checked against Spike the same way:

```
add-01       MATCH (590 words)
addi-01      MATCH (563 words)
...
xor-01       MATCH (590 words)
xori-01      MATCH (568 words)
```

Where `spike-check` diffs a retirement trace, riscv-arch-test uses its own
convention: each test writes its results into a `[begin_signature,
end_signature)` memory region as it runs, and correctness means that region
matches a reference dump byte for byte - `sim/sim_main.cpp` shadows every
data-memory write into that range and dumps it once
`tests/env/model_test.h`'s `RVMODEL_HALT` signals the test is done, and
`scripts/arch_test_diff.py` diffs it against Spike's own `+signature=`
output for the identical binary. Same deliberate-bug check as spike-check:
breaking `xor` in the ALU gets flagged at the exact word it should corrupt.

Only vendors `rv32i_m/I` (see [tests/riscv-arch-test/README.md](tests/riscv-arch-test/README.md)
for scope, what's left out and why, and why it's pinned to an older,
lighter-weight version of the framework), and reuses the same vendored Spike
build as `spike-check` - no extra setup beyond what that needs.

## Background

I originally built and verified this back in Summer 2025 using Questa, but I
lost the test programs I wrote back then. So I rebuilt verification from
scratch: instead of hand-rolling new tests, I wired up the actual upstream
`rv32ui` test sources to run under a small Verilator C++ testbench, then
layered Spike and riscv-arch-test comparisons on top once that was solid.

## License

My own code here is MIT - see [LICENSE](LICENSE). The vendored test sources
under `tests/riscv-tests/` are BSD-3-Clause (The Regents of the University of
California) - see [tests/riscv-tests/LICENSE](tests/riscv-tests/LICENSE). The
vendored sources under `tests/riscv-arch-test/` are BSD-3-Clause/Apache-2.0
(RISC-V International) - see
[tests/riscv-arch-test/COPYING.BSD](tests/riscv-arch-test/COPYING.BSD) and
[tests/riscv-arch-test/COPYING.APACHE](tests/riscv-arch-test/COPYING.APACHE).
