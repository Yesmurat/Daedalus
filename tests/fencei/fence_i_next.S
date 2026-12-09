/*
fence.i makes a store to the instruction right behind it take effect:
when the store runs, that instruction has already been fetched (and, with
caches, cached), so the core must fetch it again after the fence.i. Here
`addi a0, x0, 1` is overwritten with `addi a0, x0, 2`. riscv-tests'
fence_i writes code the core hasn't fetched yet, so it can't tell.
*/
#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV32U
RVTEST_CODE_BEGIN

	la      t0, 1f
	li      t1, 0x00200513  // addi a0, x0, 2
	li      a0, 0
	sw      t1, 0(t0)
	fence.i
1:	addi    a0, x0, 1

	TEST_CASE(2, a0, 2, nop)

	TEST_PASSFAIL

RVTEST_CODE_END

	.data
RVTEST_DATA_BEGIN
	TEST_DATA
RVTEST_DATA_END
