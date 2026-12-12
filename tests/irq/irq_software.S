// Software interrupt (MSIP): taken precisely - every instruction around it
// runs exactly once; and one arriving just as software disables interrupts
// doesn't undo that.
#include "riscv_test.h"
#include "test_macros.h"
#include "irq.h"

RVTEST_RV64M
RVTEST_CODE_BEGIN

  li s0, 0
  li t1, MIP_MSIP
  csrs mie, t1
  csrsi mstatus, MSTATUS_MIE

  li TESTNUM, 2
  li a0, 0
  li t0, MSIP
  li t1, 1
  sw t1, 0(t0)                  // pending from here on
  addi a0, a0, 1
  addi a0, a0, 1
  addi a0, a0, 1
  addi a0, a0, 1
  addi a0, a0, 1
  addi a0, a0, 1
  addi a0, a0, 1
  addi a0, a0, 1
  li t2, 1
  bne s0, t2, fail              // taken, once
  li TESTNUM, 3
  li t2, 8
  bne a0, t2, fail              // and nothing skipped or repeated

  // Pending from the cycle the instruction disabling interrupts commits:
  // it may come before that instruction, or not at all - but either way
  // interrupts end up disabled.
  li TESTNUM, 4
  li t0, MSIP
  li t1, 1
  sw t1, 0(t0)
  csrci mstatus, MSTATUS_MIE
  csrr t2, mstatus
  andi t2, t2, MSTATUS_MIE
  bnez t2, fail
  sw zero, 0(t0)

  TEST_PASSFAIL

  .align 2
  .global mtvec_handler
mtvec_handler:
  li t0, CAUSE_MSI
  csrr t1, mcause
  bne t0, t1, fail
  li t0, MSIP
  sw zero, 0(t0)
  addi s0, s0, 1
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
