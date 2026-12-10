# Vendored riscv-arch-test (rv32i_m and rv64i_m: I, M)

The `riscv-test-suite/` contents here are files copied unmodified from
[riscv-non-isa/riscv-arch-test](https://github.com/riscv-non-isa/riscv-arch-test)
at commit `9bceaf5c02fa1131625bc6228b834e9e884c5801` on the `old-framework-3.x`
branch - BSD-3-Clause/Apache-2.0, see [COPYING.BSD](COPYING.BSD) and
[COPYING.APACHE](COPYING.APACHE). That branch is the pre-rewrite, pre-"ACT4"
version of the framework: signature-based comparison against a golden model,
rather than the current `main` branch's self-checking-ELF approach, which
needs the Sail formal model, Ruby/Bundler, and a `riscv-unified-db` config to
generate tests - a lot of extra tooling for what this project can get from
Spike (already vendored under `vendor/spike`) directly.

This also skips [RISCOF](https://github.com/riscv-software-src/riscof), the
framework's usual Python orchestrator: its own bundled `spike_simple`
reference-model plugin just runs
`spike --isa=... +signature=<file> +signature-granularity=4 <elf>`, which
`vendor/spike`'s build already gives us, so `scripts/arch_test_diff.py`
calls that directly instead of pulling in RISCOF for what would otherwise be
a thin wrapper around a single command.

## Target adaptation

`tests/env/model_test.h` and `tests/env/arch_test_link.ld` are this project's
own target files (same idea as `tests/env/riscv_test.h` for riscv-tests):
`RVMODEL_HALT` stores to a fixed address `sim/sim_main.cpp` watches for in
arch-test mode, instead of the upstream `spike_simple` example's HTIF
`tohost` convention, which this core doesn't implement.

`-DTEST_CASE_1` is passed at compile time for all of them (see
`tests/Makefile`). Normally RISCOF parses each test's `RVTEST_CASE(...)`
comment string against a DUT capability YAML and passes back whichever
`TEST_CASE_N` macros apply - `RVTEST_CASE` itself is a no-op assembler macro,
so skipping this silently compiles the guarded test body out entirely. All
tests here use only `TEST_CASE_1` with no per-test variability to resolve
(no CSRs, no configurable extensions), so it's safe to just always define it
instead of pulling in RISCOF for what would otherwise be a single
always-true condition.

## Scope: `rv32i_m/I` (not all of it) and `rv32i_m/M`

The base integer suite and the M extension's (all eight tests: `mul-01`
... `remu-01`, from the same commit) are vendored - no `A`/`F`/`D`/`C`
extensions, and no `rv32i_m/privilege` (needs CSR/trap support this core
doesn't have, same reasoning as `tests/riscv-tests/README.md`'s
exclusions). The M tests use only `TEST_CASE_1` too.

Within `rv32i_m/I`, seven tests are left out entirely:
**`beq`, `bge`, `bgeu`, `blt`, `bltu`, `bne`, `jal`**. These
`riscv_ctg`-generated coverage tests compile to far more code than the rest
of the suite - `jal-01` alone needs on the order of 1.7MB of `.text`, wildly
beyond anything reasonable for this core's memory model (the largest test
actually vendored, `sltu-01`, needs about 15.4KB). Branch and jump
correctness aren't a coverage gap as a result: `tests/riscv-tests` already
vendors individual `beq`/`bne`/`blt`/`bge`/`bltu`/`bgeu`/`jal`/`jalr` tests,
and `spike-check`'s full retirement-trace comparison exercises every taken
branch, jump, and pipeline flush in every test program regardless.

## `rv64i_m`

The RV64 suites, from the same commit: `I` (with `addw`, `ld`, `sd`, ...)
and `M`, leaving out the same seven branch and jump tests for the same
reason. Their programs are bigger, so they link with
`tests/env/arch_test_link64.ld` (48K of code, 16K of data).

