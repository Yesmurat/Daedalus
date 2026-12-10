# Vendored riscv-tests (rv32ui, rv32um)

The `isa/` contents here are unmodified files copied from
[riscv-software-src/riscv-tests](https://github.com/riscv-software-src/riscv-tests)
(`isa/rv32ui/`, `isa/rv64ui/`, `isa/macros/scalar/test_macros.h`) — BSD-3-Clause,
see [LICENSE](LICENSE). `rv32ui/*.S` are thin wrappers that `#include` the
matching `rv64ui/*.S` body with `RVTEST_RV64U` redefined to the 32-bit
variant, which is how upstream shares one source between the two widths; both
directories are needed as-is for that include path to resolve.

`isa/rv32um/` - the M extension's eight tests (`mul`, `mulh`, `mulhsu`,
`mulhu`, `div`, `divu`, `rem`, `remu`) - came later, from upstream commit
`77a23fc344f6c89305c95d58aa4cf959f7d014b0` (December 2026), also
unmodified. Upstream has these as standalone 32-bit sources, no `rv64um`
wrapper needed. They use only the register-register macros, which that
commit's `test_macros.h` shares with the one vendored here (the two differ
only in a few load/store macros), so the original header was kept.

`isa/macros/scalar/test_macros.h` (`TEST_RR_OP`, `TEST_LD_OP`,
`TEST_BR2_OP_TAKEN`, the various `*_BYPASS` hazard variants, etc.) is
target-agnostic and CSR-free. The only thing swapped out is the
*environment* — `../env/riscv_test.h` in this repo replaces upstream's
`env/p/riscv_test.h`, which signals pass/fail via `ecall` caught by an
M-mode trap handler and needs PMP/CSR setup this core doesn't implement. See
that file's header comment for the substitute (a direct signature-address
store, same convention `sim/sim_main.cpp` already watches for).

## Left out of `isa/rv32ui/`, and why

One upstream rv32ui test is intentionally not vendored:

- **`ma_data`** — tests misaligned load/store *data correctness*, which
  requires either trapping on misalignment or splitting the access across
  two memory words. This core does neither (a misaligned load/store just
  addresses the wrong word), and the RISC-V spec allows an implementation to
  omit misaligned-access support entirely.

## rv32mi, and an updated test_macros.h

`isa/rv32mi/` - the machine-mode tests - and the `isa/rv64mi/` and
`isa/rv64si/` sources they `#include` come from the same upstream commit
as `rv32um` (`77a23fc344f6c89305c95d58aa4cf959f7d014b0`), unmodified. So
does `isa/macros/scalar/test_macros.h` now: it differs from the original
copy only in masking three test values to XLEN, which assembles the same
on RV32 (the rv32ui and rv32um cycle counts didn't change).

They run in upstream's trap environment, `env/p/riscv_test.h` from
riscv-test-env (commit `6de71edb142be36319e380ce782c3d1830c65d68`),
adapted to report through `SIGNATURE_ADDR` like the rest
(`tests/env/m/riscv_test.h`), with riscv-test-env's `encoding.h`
(`tests/env/encoding.h`; license in `tests/env/LICENSE-riscv-test-env`).

`isa/rv32ui/fence_i.S` and the `isa/rv64ui/fence_i.S` body it includes
came with `fence.i` (Zifencei) and the unified memory it needs, from the
same commit (`77a23fc344f6c89305c95d58aa4cf959f7d014b0`), unmodified: it
writes instructions with stores, runs `fence.i`, and executes them.

Left out: `breakpoint` (needs debug triggers, Sdtrig) and `pmpaddr` (needs
PMP), extensions this core doesn't implement - see `UNSUPPORTED` in the
Makefiles.

## RV64

`isa/rv64um/`, the RV64-only `isa/rv64ui/` tests (`addw`, `ld`, `sd`, ...)
and the rest of `isa/rv64mi/` come from the same upstream commit
(`77a23fc344f6c89305c95d58aa4cf959f7d014b0`), unmodified. `make test
XLEN=64` runs the `rv64*` directories; `ma_data` is left out, as above.

