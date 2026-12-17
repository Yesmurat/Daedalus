/*
CSR accesses that must trap as illegal instructions - no such CSR, or a
write to a read-only one - and their legal neighbours, which must not. A
trapped access leaves rd as it was. spike-check runs this too.
*/
#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV64M

// s0 counts the illegal-instruction traps
#define ILLEGAL(n, inst...)         \
test_ ## n:                         \
  li TESTNUM, n;                    \
  addi s1, s0, 1;                   \
  li a0, 5;                         \
  inst;                             \
  bne s0, s1, fail;                 \
  li t0, 5;                         \
  bne a0, t0, fail;

#define LEGAL(n, inst...)           \
test_ ## n:                         \
  li TESTNUM, n;                    \
  mv s1, s0;                        \
  inst;                             \
  bne s0, s1, fail;

RVTEST_CODE_BEGIN

  li s0, 0
  li t2, 0

  // no such CSR
  ILLEGAL( 2, csrr a0, 0x0ff)
  ILLEGAL( 3, csrrw a0, 0x7ff, x0)
  ILLEGAL( 4, csrr a0, 0xb01)

  // writes to read-only CSRs: csrrw always writes, set and clear unless
  // rs1 is x0 or the immediate 0 - whatever rs1 holds
  ILLEGAL( 5, csrrw a0, cycle, x0)
  ILLEGAL( 6, csrrwi a0, mvendorid, 0)
  ILLEGAL( 7, csrrs a0, mhartid, t2)
  ILLEGAL( 8, csrrc a0, mimpid, t2)
  ILLEGAL( 9, csrrsi a0, marchid, 1)
  ILLEGAL(10, csrrci a0, instret, 31)

  LEGAL(11, csrrs x0, mhartid, x0)
  LEGAL(12, csrrc x0, mvendorid, x0)
  LEGAL(13, csrrsi x0, marchid, 0)
  LEGAL(14, csrrci x0, mimpid, 0)

  // the first and last of the hardware counters and their events
  LEGAL(15, csrrw x0, mhpmcounter3, t2)
  LEGAL(16, csrrw x0, mhpmcounter31, t2)
  LEGAL(17, csrrw x0, mhpmevent3, t2)
  LEGAL(18, csrrw x0, mhpmevent31, t2)

  // neighbours of the ones there are, and the last of the IDs
  ILLEGAL(19, csrr a0, 0x322)
  ILLEGAL(20, csrr a0, 0x345)
  ILLEGAL(21, csrr a0, 0xf16)
  LEGAL(22, csrr x0, 0xf15)

  j pass

  .align 2
  .global mtvec_handler
mtvec_handler:
  csrr t0, mcause
  li t1, CAUSE_ILLEGAL_INSTRUCTION
  bne t0, t1, fail
  addi s0, s0, 1
  csrr t0, mepc
  addi t0, t0, 4
  csrw mepc, t0
  mret

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
RVTEST_DATA_END
