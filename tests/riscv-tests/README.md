# Vendored riscv-tests (rv32ui)

The `isa/` contents here are unmodified files copied from
[riscv-software-src/riscv-tests](https://github.com/riscv-software-src/riscv-tests)
(`isa/rv32ui/`, `isa/rv64ui/`, `isa/macros/scalar/test_macros.h`) — BSD-3-Clause,
see [LICENSE](LICENSE). `rv32ui/*.S` are thin wrappers that `#include` the
matching `rv64ui/*.S` body with `RVTEST_RV64U` redefined to the 32-bit
variant, which is how upstream shares one source between the two widths; both
directories are needed as-is for that include path to resolve.

`isa/macros/scalar/test_macros.h` (`TEST_RR_OP`, `TEST_LD_OP`,
`TEST_BR2_OP_TAKEN`, the various `*_BYPASS` hazard variants, etc.) is
target-agnostic and CSR-free. The only thing swapped out is the
*environment* — `../env/riscv_test.h` in this repo replaces upstream's
`env/p/riscv_test.h`, which signals pass/fail via `ecall` caught by an
M-mode trap handler and needs PMP/CSR setup this core doesn't implement. See
that file's header comment for the substitute (a direct signature-address
store, same convention `sim/sim_main.cpp` already watches for).

## Left out of `isa/rv32ui/`, and why

Two upstream rv32ui tests are intentionally not vendored:

- **`fence_i`** — exercises the `fence.i` instruction, which is the
  `Zifencei` extension, not base RV32I. This core doesn't decode it (it
  would fall through the control decoder's undefined-opcode case and behave
  as a no-op — accidentally "passing" without ever exercising real `fence.i`
  logic wouldn't mean anything).
- **`ma_data`** — tests misaligned load/store *data correctness*, which
  requires either trapping on misalignment or splitting the access across
  two memory words. This core does neither (a misaligned load/store just
  addresses the wrong word), and the RISC-V spec allows an implementation to
  omit misaligned-access support entirely.
