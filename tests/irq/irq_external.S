// External interrupt: the UART, idle, is ready to send; enabling its
// interrupt raises MEIP.
#include "riscv_test.h"
#include "test_macros.h"
#include "irq.h"

RVTEST_RV32M
RVTEST_CODE_BEGIN

  li s0, 0
  li t1, MIP_MEIP
  csrs mie, t1
  csrsi mstatus, MSTATUS_MIE

  li TESTNUM, 2
  li t0, IRQ_EN
  li t1, 1
  sw t1, 0(t0)
1:beqz s0, 1b

  li TESTNUM, 3                 // and it stays off once the handler disables it
  nop; nop; nop; nop; nop; nop; nop; nop
  li t2, 1
  bne s0, t2, fail

  TEST_PASSFAIL

  .align 2
  .global mtvec_handler
mtvec_handler:
  li t0, CAUSE_MEI
  csrr t1, mcause
  bne t0, t1, fail
  li t0, IRQ_EN
  sw zero, 0(t0)
  addi s0, s0, 1
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
