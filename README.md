# rv32i

A 5-stage pipelined RV32I core written in SystemVerilog, verified against the
official [riscv-tests](https://github.com/riscv-software-src/riscv-tests)
`rv32ui` suite under an automated Verilator regression flow.

This started as a Summer 2025 project verified interactively in Questa. The
Questa-era test programs are gone, so the RTL has since been re-verified from
scratch: the real `rv32ui` test sources (not hand-written substitutes) run
under a small Verilator C++ testbench, self-checking via a pass/fail
signature convention. That re-verification pass also turned up and fixed a
handful of real pipeline bugs the original hand-written tests never happened
to exercise (see [Verification notes](#verification-notes)).

## Architecture

The core follows the classic 5-stage in-order pipeline from *Digital Design
and Computer Architecture: RISC-V Edition* (Harris & Harris) - IF, ID, EX,
MEM, WB - extended with custom logic for byte/halfword loads and stores
(`loadext`, per-byte `dmem` write enables) that the textbook's word-only base
design doesn't cover.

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

The hazard unit resolves data hazards by forwarding from the MEM and WB
stages into EX (`ForwardAE`/`ForwardBE`), stalls one cycle on a load-use
hazard, and flushes IF/ID on a taken branch or jump. No privileged ISA (CSRs,
traps, interrupts) or misaligned-access support is implemented.

## Repository layout

```
rtl/               synthesizable SystemVerilog (core + memories)
sim/               Verilator C++ testbench and build
tests/riscv-tests/ vendored official riscv-tests rv32ui sources (BSD-3-Clause)
tests/env/         this repo's own minimal test environment (replaces
                   upstream's CSR/trap-dependent one - see below)
scripts/           elf2hex.py: ELF -> $readmemh hex conversion
```

## Running the tests

Prerequisites:

- [Verilator](https://verilator.org/)
- A `riscv64-unknown-elf-gcc` toolchain targeting `-march=rv32i -mabi=ilp32`
  (Debian/Ubuntu: `apt install gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf`)
- Python 3

```
make test
```

This builds the Verilator simulation once, assembles/links every vendored
`rv32ui` test, converts each to instruction/data memory hex images, and runs
them all against the core:

```
add          PASS (485 cycles)
addi         PASS (239 cycles)
and          PASS (585 cycles)
...
xor          PASS (588 cycles)
xori         PASS (219 cycles)
```

All 40 currently pass. `make test` exits non-zero if any test fails, so it's
CI-friendly (see `.github/workflows/ci.yml`).

### Test methodology

`tests/riscv-tests/isa/` holds unmodified files copied from upstream
riscv-tests: the `rv32ui`/`rv64ui` test bodies (`add.S`, `lb.S`, `beq.S`, ...)
and `isa/macros/scalar/test_macros.h` (the target-agnostic `TEST_RR_OP`,
`TEST_LD_OP`, `TEST_BR2_OP_TAKEN`, bypass/hazard variants, etc. that generate
each test's actual check sequences). See
[tests/riscv-tests/README.md](tests/riscv-tests/README.md) for exactly what
was vendored, what was left out and why, and license details.

What's *not* upstream is the environment those test bodies run in. Upstream's
`env/p/riscv_test.h` signals pass/fail via `ecall` caught by an M-mode trap
handler, which needs CSR and trap support this core doesn't implement.
`tests/env/riscv_test.h` provides the same macro API
(`RVTEST_CODE_BEGIN`/`END`, `RVTEST_PASS`/`FAIL`, ...) but signals completion
by storing to a fixed address (`SIGNATURE_ADDR`, `0x1ffc`) instead: `1` means
every check passed, and `(testnum << 1) | 1` reports which check failed.
`sim/sim_main.cpp` watches the data-memory write bus for that store and
reports PASS/FAIL/TIMEOUT accordingly.

The test list itself (`TESTS` in both Makefiles) is derived from whatever's
under `tests/riscv-tests/isa/rv32ui/`, so vendoring another upstream test
file is enough to add it to the suite - no list to hand-maintain.

### Inspecting a failure

Set `SIM_VCD=<path>` when invoking the simulation binary directly to dump a
waveform:

```
SIM_VCD=/tmp/add.vcd sim/obj_dir/Vtop +TESTNAME=add \
    +IMEM=tests/build/add.imem.hex +DMEM=tests/build/add.dmem.hex
```

## Verification notes

Bringing up this Verilator flow surfaced a few real bugs that the original
Questa testbench's hand-written tests hadn't triggered:

- `IFIDregister`/`IDEXregister` cleared on `posedge` of a *combinational*
  flush signal that itself depended on those same registers' outputs
  (`FlushD`/`FlushE`, derived from `PCSrcE`) - an async-reset-through-feedback
  pattern that silently dropped branch/jump control signals. Fixed by
  clearing them synchronously instead.
- `jumpRegD` (selects PC-relative vs. register-relative jump targets) was
  swapped between `jal`/`jalr`, and also wrong for branches, in `maindec`'s
  control table.
- The register file's write-first bypass could return a same-cycle garbage
  write to `x0` instead of the hardwired zero (`x0` is written on every
  `jal`/`jalr` with `rd=x0`, e.g. `j`/`ret`, which is extremely common).
- Sub-word stores (`sb`/`sh`) at a nonzero byte offset wrote from the wrong
  bit range of the store-data bus instead of the value's low-order bits.

## License

This repository's own code is MIT - see [LICENSE](LICENSE). The vendored
test sources under `tests/riscv-tests/` are BSD-3-Clause (The Regents of the
University of California) - see
[tests/riscv-tests/LICENSE](tests/riscv-tests/LICENSE).
