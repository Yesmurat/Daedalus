// Memory is below 4 GB (rtl/core.sv's PABITS): the caches refuse a fetch,
// load or store above it. A load raises a load access fault (5), a store a
// store access fault (7), with mtval the address; a fetch an instruction
// access fault (1), with mepc and mtval its PC. Nothing is read, written or
// run at the address's low 32 bits, where the caches' shorter tags would
// otherwise find it. Only on the cached SoCs: the plain RAM refuses nothing.
#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV64M
RVTEST_CODE_BEGIN

  la s4, tdat                   // a word in memory
  li s5, 1
  slli s5, s5, 32               // 4 GB

  // A load from its alias above 4 GB, with the line in the cache
  li TESTNUM, 2
  ld t0, 0(s4)
  li s0, 0                      // traps taken
  li s1, 5                      // the cause expected
  add s2, s4, s5                // and mtval
  li a0, 0x1234
  ld a0, 0(s2)
  li t2, 1
  bne s0, t2, fail
  li t2, 0x1234
  bne a0, t2, fail              // nothing written

  // A store to it: the word in memory keeps its value
  li TESTNUM, 3
  li s0, 0
  li s1, 7
  sd a0, 0(s2)
  li t2, 1
  bne s0, t2, fail
  ld t0, 0(s4)
  li t2, 0x5555aaaa
  bne t0, t2, fail

  // A load with only the top bit set
  li TESTNUM, 4
  li s0, 0
  li s1, 5
  li s2, 1
  slli s2, s2, 63
  add s2, s2, s4
  lw a0, 0(s2)
  li t2, 1
  bne s0, t2, fail

  // A load and a store whose alias isn't in the cache: no fill, no write
  li TESTNUM, 5
  li s0, 0
  li s1, 5
  la t0, tdat2
  add s2, t0, s5
  li a0, 0x1234
  ld a0, 0(s2)
  li t2, 1
  bne s0, t2, fail
  li t2, 0x1234
  bne a0, t2, fail
  li TESTNUM, 6
  li s0, 0
  li s1, 7
  la t0, tdat3
  add s2, t0, s5
  sd zero, 0(s2)
  li t2, 1
  bne s0, t2, fail
  la t0, tdat3
  ld t0, 0(t0)
  li t2, 0x3333cccc
  bne t0, t2, fail

  // A jump above 4 GB, to the alias of code that would fail: the fetch
  // traps, and the handler returns to s3
  li TESTNUM, 7
  li s0, 0
  li s1, 1
  la t0, trap_target
  add s2, t0, s5
  la s3, 1f
  jr s2
  j fail
1:
  li t2, 1
  bne s0, t2, fail

  // A call there through a predicted return: the same, from a ret
  li TESTNUM, 8
  li s0, 0
  la s3, 2f
  mv ra, s2
  ret
  j fail
2:
  li t2, 1
  bne s0, t2, fail

  // A jump to the alias of code in the cache: store_word, run once (its
  // store leaves the word as it was), then reached from above 4 GB with
  // s6 zero - it mustn't run
  li TESTNUM, 9
  li s6, 0x5555aaaa
  call store_word
  li s6, 0
  li s0, 0
  li s1, 1
  la t0, store_word
  add s2, t0, s5
  la s3, 3f
  jr s2
  j fail
3:
  li t2, 1
  bne s0, t2, fail

  // Memory still answers after it all
  li TESTNUM, 10
  ld t0, 0(s4)
  li t2, 0x5555aaaa
  bne t0, t2, fail

  TEST_PASSFAIL

store_word:
  sd s6, 0(s4)
  ret

trap_target:                    // reached only if a refused fetch ran
  sd zero, 0(s4)
  j fail

  .align 2
  .global mtvec_handler
mtvec_handler:
  csrr t0, mcause
  bne t0, s1, fail
  csrr t0, mtval
  bne t0, s2, fail
  addi s0, s0, 1
  csrr t0, mepc
  li t1, 1
  beq s1, t1, 4f                // a fetch: back to s3
  addi t0, t0, 4                // past the refused access
  csrw mepc, t0
  mret
4:
  bne t0, s2, fail              // mepc is the refused PC
  csrw mepc, s3
  mret

RVTEST_CODE_END

  .data
RVTEST_DATA_BEGIN
  TEST_DATA
  .align 3
tdat: .dword 0x5555aaaa
  .align 6                      // lines of their own, never read but here
tdat2: .dword 0x2222dddd
  .align 6
tdat3: .dword 0x3333cccc
RVTEST_DATA_END
