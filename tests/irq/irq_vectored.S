// Vectored mtvec: an interrupt goes to BASE + 4 x cause (the timer's, 7),
// exceptions still to BASE.
#include "riscv_test.h"
#include "test_macros.h"
#include "irq.h"

RVTEST_RV32M
RVTEST_CODE_BEGIN

  li s0, 0
  la t0, vectors
  ori t0, t0, 1                 // MODE = vectored
  csrw mtvec, t0
  li t1, MIP_MTIP | MIP_MSIP
  csrs mie, t1
  csrsi mstatus, MSTATUS_MIE

  li TESTNUM, 2                 // the timer: entry 7
  li t3, 20
  TIMER_IN(t3, t0, t1)
1:beqz s0, 1b
  li t2, 7
  bne s0, t2, fail

  li TESTNUM, 3                 // the software interrupt: entry 3
  li s0, 0
  li t0, MSIP
  li t1, 1
  sw t1, 0(t0)
1:beqz s0, 1b
  li t2, 3
  bne s0, t2, fail

  TEST_PASSFAIL                 // ecall: an exception, to BASE

  // The table: BASE takes exceptions, to the environment's trap vector
  .align 6
vectors:
  j trap_vector                 // 0: exceptions
  j fail                        // 1
  j fail                        // 2
  j msi                         // 3: machine software interrupt
  j fail                        // 4
  j fail                        // 5
  j fail                        // 6
  j mti                         // 7: machine timer interrupt
  j fail                        // 8
  j fail                        // 9
  j fail                        // 10
  j fail                        // 11

mti:
  TIMER_OFF(t5, t6)
  li s0, 7
  mret
msi:
  li t5, MSIP
  sw zero, 0(t5)
  li s0, 3
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
