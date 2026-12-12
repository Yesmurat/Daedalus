// I/O accesses outside the peripherals' map (0x4000_0000-0x4002_FFFF) are
// refused: a load raises a load access fault (5), a store a store access
// fault (7), with mtval the address; the load writes nothing. Through the
// caches, the refusal is the AXI4-Lite slave's DECERR.
#include "riscv_test.h"
#include "test_macros.h"
#include "irq.h"

RVTEST_RV64M
RVTEST_CODE_BEGIN

  // A load from beyond the map
  li TESTNUM, 2
  li s0, 0                      // traps taken
  li s1, 5                      // the cause expected
  li s2, 0x40040000             // and mtval
  li a0, 0x1234
  lw a0, 0(s2)
  li t2, 1
  bne s0, t2, fail
  li t2, 0x1234
  bne a0, t2, fail              // nothing written

  // A store to the map's fourth bank, which has no registers (its address
  // would land on the UART if decoded only by its low bits)
  li TESTNUM, 3
  li s0, 0
  li s1, 7
  li s2, 0x40030004
  sw a0, 0(s2)
  li t2, 1
  bne s0, t2, fail

  // A mapped register still answers: MSIP reads back what's written
  li TESTNUM, 4
  li s0, 0
  li t0, MSIP
  sw zero, 0(t0)
  lw t1, 0(t0)
  bnez t1, fail
  bnez s0, fail

  TEST_PASSFAIL

  .align 2
  .global mtvec_handler
mtvec_handler:
  csrr t0, mcause
  bne t0, s1, fail
  csrr t0, mtval
  bne t0, s2, fail
  addi s0, s0, 1
  csrr t0, mepc
  addi t0, t0, 4                // past the refused access
  csrw mepc, t0
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
