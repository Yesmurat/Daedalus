# Vendored riscv-tests (rv64ui, rv64um, rv64mi)

The `isa/` contents here are unmodified files copied from
[riscv-software-src/riscv-tests](https://github.com/riscv-software-src/riscv-tests)
- BSD-3-Clause, see [LICENSE](LICENSE):

- `isa/rv64ui/`: the base integer tests, the RV64-only ones (`addw`, `ld`,
  `sd`, ...) included;
- `isa/rv64um/`: the M extension's, the W forms included;
- `isa/rv64mi/`: the machine-mode tests, with the `isa/rv64si/` sources
  some of them `#include`;
- `isa/macros/scalar/test_macros.h` (`TEST_RR_OP`, `TEST_LD_OP`,
  `TEST_BR2_OP_TAKEN`, the various `*_BYPASS` hazard variants, etc.):
  target-agnostic and CSR-free.

They come from upstream commit `77a23fc344f6c89305c95d58aa4cf959f7d014b0`
(December 2026). The RV32 directories (`rv32ui`, `rv32um`, `rv32mi`) were
removed with RV32 in Phase 8; they're at the `rv32-final` tag.

The only thing swapped out is the *environment*. `../env/riscv_test.h`, for
`rv64ui` and `rv64um`, replaces upstream's `env/p/riscv_test.h`, which
signals pass/fail via `ecall` caught by an M-mode trap handler: a direct
store to a signature address instead, the convention `sim/sim_main.cpp`
watches for (see that file's header comment). The machine-mode tests run in
upstream's trap environment, `env/p/riscv_test.h` from riscv-test-env
(commit `6de71edb142be36319e380ce782c3d1830c65d68`), adapted to report
through `SIGNATURE_ADDR` like the rest (`tests/env/m/riscv_test.h`), with
riscv-test-env's `encoding.h` (`tests/env/encoding.h`; license in
`tests/env/LICENSE-riscv-test-env`).

## Left out, and why

- **`ma_data`** (`rv64ui`): tests misaligned load/store *data
  correctness*, which requires either handling misalignment in hardware or
  emulating it in a trap handler; this environment has no such handler, and
  the spec allows an implementation to omit misaligned-access support.
- **`breakpoint`** (`rv64mi`, needs debug triggers, Sdtrig) and **`pmpaddr`**
  (needs PMP): extensions this core doesn't implement - see `UNSUPPORTED`
  in the Makefiles.

## fence_i

`isa/rv64ui/fence_i.S` writes instructions with stores, runs `fence.i`, and
executes them. Ubuntu 24.04's assembler (GNU as 2.42) encodes the wrong
register in a store to a numeric local label, so `tests/Makefile` builds it
from a copy with its two labels renamed; nothing else changes.
