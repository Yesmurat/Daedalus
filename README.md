# rv32i

A 5-stage pipelined RV32I core I wrote in SystemVerilog, now checked against
the official [riscv-tests](https://github.com/riscv-software-src/riscv-tests)
`rv32ui` suite through an automated Verilator flow.

I originally built and verified this back in Summer 2025 using Questa, but I
lost the test programs I wrote back then. So I rebuilt verification from
scratch: instead of hand-rolling new tests, I wired up the actual upstream
`rv32ui` test sources to run under a small Verilator C++ testbench.

## Architecture

It's the classic 5-stage in-order pipeline from *Digital Design and Computer
Architecture: RISC-V Edition* (Harris & Harris) - IF, ID, EX, MEM, WB - plus
some extra logic for byte/halfword loads and stores (`loadext`, per-byte
`dmem` write enables) since the textbook version only really covers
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
is taken. There's no privileged ISA here - no CSRs, no traps, no
interrupts - and misaligned accesses aren't supported either.

## Repository layout

```
rtl/               synthesizable SystemVerilog (core + memories)
sim/               Verilator C++ testbench and build
tests/riscv-tests/ vendored official riscv-tests rv32ui sources (BSD-3-Clause)
tests/env/         my own minimal test environment (replaces
                   upstream's CSR/trap-dependent one - see below)
scripts/           elf2hex.py: ELF -> $readmemh hex conversion
```

## Running the tests

Grab the repo:

```
git clone https://github.com/Yesmurat/rv32i.git
cd rv32i
```

You'll need [Verilator](https://verilator.org/), a `riscv64-unknown-elf-gcc`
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
riscv-tests: the `rv32ui`/`rv64ui` test bodies (`add.S`, `lb.S`, `beq.S`,
...) plus `isa/macros/scalar/test_macros.h`, which defines the
target-agnostic macros (`TEST_RR_OP`, `TEST_LD_OP`, `TEST_BR2_OP_TAKEN`, the
bypass/hazard variants, etc.) that actually generate each test's checks. See
[tests/riscv-tests/README.md](tests/riscv-tests/README.md) for what got
vendored, what I left out and why, and license details.

The one thing that isn't upstream is the environment those tests run in.
Upstream's `env/p/riscv_test.h` reports pass/fail through `ecall`, caught by
an M-mode trap handler - which needs CSR and trap support this core doesn't
have. So `tests/env/riscv_test.h` implements the same macro API
(`RVTEST_CODE_BEGIN`/`END`, `RVTEST_PASS`/`FAIL`, ...) but signals completion
by writing to a fixed address instead (`SIGNATURE_ADDR`, `0x1ffc`): `1` means
everything passed, `(testnum << 1) | 1` says which check failed.
`sim/sim_main.cpp` just watches the data-memory write bus for that store and
reports PASS/FAIL/TIMEOUT.

The test list (`TESTS` in both Makefiles) is derived straight from whatever's
sitting in `tests/riscv-tests/isa/rv32ui/`, so adding another upstream test
is just a matter of vendoring the file - nothing to hand-maintain.

### Debugging a failure

Pass `SIM_VCD=<path>` when running the simulator directly and it'll dump a
waveform:

```
SIM_VCD=/tmp/add.vcd sim/obj_dir/Vtop +TESTNAME=add \
    +IMEM=tests/build/add.imem.hex +DMEM=tests/build/add.dmem.hex
```

## License

My own code here is MIT - see [LICENSE](LICENSE). The vendored test sources
under `tests/riscv-tests/` are BSD-3-Clause (The Regents of the University of
California) - see [tests/riscv-tests/LICENSE](tests/riscv-tests/LICENSE).
