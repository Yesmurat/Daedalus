# rv32i

A 5-stage pipelined RV32I core written in SystemVerilog, with an automated,
self-checking Verilator regression suite covering every RV32I instruction
type.

This started as a Summer 2025 project verified interactively in Questa. The
Questa-era test programs are gone, so the RTL has since been re-verified from
scratch with a new Verilator-based flow: fresh assembly test programs
(one file per instruction type), a small C++ testbench, and a pass/fail
signature convention borrowed from [riscv-tests](https://github.com/riscv-software-src/riscv-tests).
That re-verification pass also turned up and fixed a handful of real pipeline
bugs the original hand-written tests never happened to exercise (see
[Verification notes](#verification-notes)).

## Architecture

The core follows the classic 5-stage in-order pipeline from *Digital Design
and Computer Architecture: RISC-V Edition* (Harris & Harris) — IF, ID, EX,
MEM, WB — extended with custom logic for byte/halfword loads and stores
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
hazard, and flushes IF/ID on a taken branch or jump.

## Repository layout

```
rtl/     synthesizable SystemVerilog (core + memories)
sim/     Verilator C++ testbench and build
tests/   self-checking RV32I assembly tests, linker script, macros
scripts/ elf2hex.py: ELF -> $readmemh hex conversion
```

`sim/questa_tb.sv` is the original clock/reset-only testbench used for
waveform-based verification in Questa/ModelSim; it's kept for anyone who
wants to drive the core from a real HDL simulator instead of Verilator. Point
it at one of the generated test programs the same way the Verilator harness
does, e.g. `vsim top_tb +IMEM=tests/build/rtype.imem.hex +DMEM=tests/build/rtype.dmem.hex`.

## Running the tests

Prerequisites: [Verilator](https://verilator.org/), a `riscv64-unknown-elf-gcc`
toolchain (targets `-march=rv32i -mabi=ilp32` — Debian/Ubuntu:
`apt install gcc-riscv64-unknown-elf binutils-riscv64-unknown-elf`), and
Python 3.

```
make test
```

This builds the Verilator simulation once, assembles/links every program
under `tests/asm/`, converts each to instruction/data memory hex images, and
runs them all against the core:

```
rtype        PASS (124 cycles)
itype_alu    PASS (103 cycles)
itype_load   PASS (78 cycles)
stype        PASS (69 cycles)
btype        PASS (147 cycles)
utype        PASS (36 cycles)
jtype        PASS (42 cycles)
hazards      PASS (82 cycles)
```

`make test` exits non-zero if any test fails, so it's CI-friendly (see
`.github/workflows/ci.yml`).

### Test methodology

Each program in `tests/asm/` targets one instruction category (R-type,
I-type ALU, I-type loads, S-type, B-type, U-type, J-type) or pipeline hazards,
using the `TEST_CASE`/`TEST_CASE_RR` macros in `tests/common/test_macros.h`.
On completion, a program writes a signature word to a fixed data address
(`SIGNATURE_ADDR`, `0x1ffc`): `1` means every check passed, and
`(testnum << 1) | 1` reports which check failed. `sim/sim_main.cpp` watches
the data-memory write bus for that store and reports PASS/FAIL/TIMEOUT
accordingly.

To add a test case, add a `TEST_CASE`/`TEST_CASE_RR` invocation to an existing
file, or add a new `tests/asm/*.S` file and list it in `TESTS` in both
`tests/Makefile` and the root `Makefile`.

### Inspecting a failure

Set `SIM_VCD=<path>` when invoking the simulation binary directly to dump a
waveform:

```
SIM_VCD=/tmp/rtype.vcd sim/obj_dir/Vtop +TESTNAME=rtype \
    +IMEM=tests/build/rtype.imem.hex +DMEM=tests/build/rtype.dmem.hex
```

## Verification notes

Bringing up this Verilator flow surfaced a few real bugs that the original
Questa testbench's hand-written tests hadn't triggered:

- `IFIDregister`/`IDEXregister` cleared on `posedge` of a *combinational*
  flush signal that itself depended on those same registers' outputs
  (`FlushD`/`FlushE`, derived from `PCSrcE`) — an async-reset-through-feedback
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

MIT — see [LICENSE](LICENSE).
