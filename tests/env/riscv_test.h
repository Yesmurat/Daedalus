/*
Minimal riscv_test.h environment for the user-level tests (rv64ui, rv64um);
the machine-mode ones use env/m.

The vendored test bodies under tests/riscv-tests/isa/{rv64ui,rv64um}/ and
tests/riscv-tests/isa/macros/scalar/test_macros.h are unmodified upstream
riscv-tests sources (see tests/riscv-tests/LICENSE), but upstream's own
environment (env/p/riscv_test.h in the riscv-test-env repo) sets up a
trap vector, PMPs, and signals pass/fail via `ecall` caught by an M-mode
trap handler writing to a `tohost` HTIF location - none of which the
user-level tests need.

This header provides the same macro API the test bodies expect
(RVTEST_RV32U/RVTEST_CODE_BEGIN/END, RVTEST_PASS/FAIL, RVTEST_DATA_BEGIN/
END, TESTNUM) but signals pass/fail the same way the rest of this repo's
tooling does: a store to SIGNATURE_ADDR that sim/sim_main.cpp watches for
(1 = pass, (testnum << 1) | 1 = which TEST_CASE failed). x31 is reserved
as scratch for that store - none of the vendored test bodies use it.
*/
#ifndef _ENV_RISCV_TEST_H
#define _ENV_RISCV_TEST_H

#define SIGNATURE_ADDR 0x80002ffc

#define RVTEST_RV32U \
  .macro init;       \
  .endm

#define RVTEST_RV64U RVTEST_RV32U

#define RVTEST_CODE_BEGIN \
  .section .text.init;    \
  .align 2;                \
  .globl _start;           \
_start:                    \
  li TESTNUM, 0;           \
  init;

#define RVTEST_CODE_END

#define TESTNUM gp

// fence.i (spelled out: not every test is built with Zifencei) writes the
// result back from a write-back data cache, so it shows on the memory bus
// (sim/chip_top.sv)
#define FLUSH_RESULT .word 0x0000100f

#define RVTEST_PASS          \
  li   TESTNUM, 1;           \
  li   x31, SIGNATURE_ADDR;  \
  sw   TESTNUM, 0(x31);      \
  FLUSH_RESULT;              \
2:  j 2b

#define RVTEST_FAIL           \
1:  beqz TESTNUM, 1b;         \
  slli TESTNUM, TESTNUM, 1;   \
  ori  TESTNUM, TESTNUM, 1;   \
  li   x31, SIGNATURE_ADDR;   \
  sw   TESTNUM, 0(x31);       \
  FLUSH_RESULT;               \
2:  j 2b

#define RVTEST_DATA_BEGIN .align 4;
#define RVTEST_DATA_END   .align 4;

#endif
