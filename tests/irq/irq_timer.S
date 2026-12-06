// Timer interrupt: held off while disabled, taken once enabled, with the
// handler seeing the right mcause and mstatus; and one set in the future
// doesn't come early.
#include "riscv_test.h"
#include "test_macros.h"
#include "irq.h"

RVTEST_RV32M
RVTEST_CODE_BEGIN

  li s0, 0                      // interrupts taken

  // Pending but disabled (mstatus.MIE = 0): nothing happens, mip shows it
  li TESTNUM, 2
  li t0, MTIMECMPH
  sw zero, 0(t0)
  li t0, MTIMECMP
  sw zero, 0(t0)
  li t1, MIP_MTIP
  csrs mie, t1
  nop; nop; nop; nop; nop; nop; nop; nop
  bnez s0, fail
  li TESTNUM, 3
  csrr t2, mip
  and t2, t2, t1
  beqz t2, fail

  // Enabled: taken
  li TESTNUM, 4
  csrsi mstatus, MSTATUS_MIE
1:beqz s0, 1b
  li TESTNUM, 5
  csrr t2, mstatus              // mret turned MIE back on
  andi t2, t2, MSTATUS_MIE
  beqz t2, fail

  // 300 cycles ahead: not before 250 have gone by
  li TESTNUM, 6
  li t3, 300
  TIMER_IN(t3, t0, t1)
  li t0, MTIME
  lw a0, 0(t0)                  // the start
  li t4, 2
1:bne s0, t4, 1b                // until the second interrupt
  lw a1, 0(t0)
  sub a1, a1, a0
  li t2, 250
  bltu a1, t2, fail

  TEST_PASSFAIL

  .align 2
  .global mtvec_handler
mtvec_handler:
  li t0, CAUSE_MTI
  csrr t1, mcause
  bne t0, t1, fail
  csrr t1, mstatus              // in the handler: MIE off, MPIE on
  andi t2, t1, MSTATUS_MIE
  bnez t2, fail
  andi t2, t1, MSTATUS_MPIE
  beqz t2, fail
  TIMER_OFF(t0, t1)
  addi s0, s0, 1
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
