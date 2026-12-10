/*
Returns the return-address stack gets wrong must still go where rs1 says:
calls nested deeper than the stack, a function that changes its return
address, returns with an offset, through x5, swaps between coroutines, and
calls on a mispredicted path.
*/
#include "riscv_test.h"
#include "test_macros.h"

#if __riscv_xlen == 64
#define SAVE sd
#define LOAD ld
#else
#define SAVE sw
#define LOAD lw
#endif

RVTEST_RV64U
RVTEST_CODE_BEGIN

  la sp, stack_top

  // 2: nested 12 deep, each level adding on the way back
  li TESTNUM, 2
  li a0, 12
  li a1, 0
  call nest
  li t1, 78
  bne a1, t1, fail

  // 3: the function returns somewhere else than it was called from
  li TESTNUM, 3
  li a1, 0
  call elsewhere
  j fail            // where the stack says it returns
here:
  li t1, 5
  bne a1, t1, fail

  // 4: a return with an offset skips what follows the call
  li TESTNUM, 4
  li a1, 0
  call skipper
  j fail
  addi a1, a1, 1
  li t1, 1
  bne a1, t1, fail

  // 5: calls and returns through x5, the other link register
  li TESTNUM, 5
  li a1, 0
  jal t0, through_t0
  addi a1, a1, 1
  li t1, 11
  bne a1, t1, fail

  // 6: two coroutines swapping: jalr that pops and pushes at once
  li TESTNUM, 6
  li a1, 0
  jal ra, coroutine
  addi a1, a1, 1    // after the first yield
  jalr t0, 0(ra)    // 	back into it, to return here
  addi a1, a1, 1    // after it finishes
  li t1, 202
  bne a1, t1, fail

  // 7: calls fetched on a mispredicted path leave no trace that matters
  li TESTNUM, 7
  li a1, 0
  li s2, 20
loop:
  call count
  andi t1, s2, 1
  beqz t1, 1f       // alternates: the counter keeps guessing wrong
  call count
1:
  addi s2, s2, -1
  bnez s2, loop
  li t1, 30
  bne a1, t1, fail

  j pass

nest:
  addi sp, sp, -16
  SAVE ra, 0(sp)
  SAVE a0, 8(sp)
  beqz a0, 1f
  addi a0, a0, -1
  call nest
1:
  LOAD a0, 8(sp)
  add a1, a1, a0
  LOAD ra, 0(sp)
  addi sp, sp, 16
  ret

elsewhere:
  li a1, 5
  la ra, here
  ret

skipper:
  li a1, 0
  jalr x0, 4(ra)

through_t0:
  li a1, 10
  jr t0

coroutine:
  mv t0, ra         // the caller's return address
  li a1, 100
  jalr ra, 0(t0)    // yield: pops the caller's, pushes where to resume
  addi a1, a1, 100
  jalr x0, 0(t0)

count:
  addi a1, a1, 1
  ret

  TEST_PASSFAIL

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 4
  .zero 512
stack_top:
RVTEST_DATA_END
