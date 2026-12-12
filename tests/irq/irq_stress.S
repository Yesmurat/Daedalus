// Interrupts are precise, wherever they land: a workload of divides,
// multiplies, loads and stores, load-use pairs, data-dependent branches
// (mispredicts) and calls runs once undisturbed, then again with the timer
// interrupting it every 100-163 cycles (a pseudo-random delay) - and must
// give exactly the same result, register and memory. (Much more often, and
// with the memories stalling heavily, the handler alone fills the gap.)
//
// The handler uses only t5 and t6 (which the environment's trap vector
// already has) and s9-s11, which the workload leaves alone.
#include "riscv_test.h"
#include "test_macros.h"
#include "irq.h"

#define ITER 150

RVTEST_RV64M
RVTEST_CODE_BEGIN

  li s10, 0xACE1                // LFSR, for the timer's delays
  li s11, 0                     // interrupts taken

  // Undisturbed
  jal ra, clear
  jal ra, work
  mv s6, a0
  jal ra, checksum
  mv s7, a0

  // Interrupted
  jal ra, clear
  li t0, MIP_MTIP
  csrs mie, t0
  li s9, 50
  TIMER_IN(s9, t0, t1)
  csrsi mstatus, MSTATUS_MIE
  jal ra, work
  csrci mstatus, MSTATUS_MIE
  TIMER_OFF(t0, t1)
  mv s8, a0
  jal ra, checksum

  li TESTNUM, 2                 // the same register result
  bne s8, s6, fail
  li TESTNUM, 3                 // the same memory
  bne a0, s7, fail
  li TESTNUM, 4                 // and it was interrupted, many times
  li t0, 50
  bltu s11, t0, fail

  TEST_PASSFAIL

// The workload: returns its result in a0
work:
  mv s0, ra
  li a0, 0x12345678
  li a1, 1
  la a2, buf
1:mul a3, a0, a1
  addi a4, a1, 7
  div a5, a3, a4
  rem a6, a3, a4
  xor a0, a0, a5
  add a0, a0, a6
  andi a7, a1, 15
  slli a7, a7, 2
  add a7, a2, a7
  lw s1, 0(a7)
  add s1, s1, a0                // load-use
  sw s1, 0(a7)
  sb a0, 1(a7)
  lbu s2, 1(a7)
  add a0, a0, s2
  andi s3, a0, 3
  beqz s3, 2f                   // data-dependent: mispredicts
  addi a0, a0, 3
2:srli s4, a0, 7
  bltu s4, a1, 3f
  sub a0, a0, a1
3:jal ra, mix
  addi a1, a1, 1
  li s5, ITER
  bne a1, s5, 1b
  mv ra, s0
  ret

mix:
  xori a0, a0, 0x5a5
  ret

// buf[] = 0
clear:
  la a2, buf
  li a3, 16
1:sw zero, 0(a2)
  addi a2, a2, 4
  addi a3, a3, -1
  bnez a3, 1b
  ret

// a0 = sum of buf[], rotated as it goes
checksum:
  la a2, buf
  li a3, 16
  li a0, 0
1:lw a4, 0(a2)
  slli a5, a0, 5
  srli a0, a0, 27
  or a0, a0, a5
  add a0, a0, a4
  addi a2, a2, 4
  addi a3, a3, -1
  bnez a3, 1b
  ret

  .align 2
  .global mtvec_handler
mtvec_handler:
  csrr t5, mcause
  li t6, CAUSE_MTI
  bne t5, t6, fail
  andi t5, s10, 1               // step the LFSR
  neg t5, t5
  li t6, 0xB400
  and t5, t5, t6
  srli s10, s10, 1
  xor s10, s10, t5
  andi s9, s10, 63              // the next delay: 100-163 cycles
  addi s9, s9, 100
  TIMER_IN(s9, t5, t6)
  addi s11, s11, 1
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
buf:
  .fill 16, 4, 0
RVTEST_DATA_END
