/*
Reserved encodings must trap as illegal instructions: neighbours of real
ones, and what only the other XLEN has. riscv-formal's `ill` check tries the
all-zero word alone, and rv32mi/rv64mi's `illegal` a few others. Each is a
.word here, so the assembler doesn't object; spike-check runs this too, as
Spike agrees about which are illegal.
*/
#include "riscv_test.h"
#include "test_macros.h"

RVTEST_RV64M

// s0 counts the illegal-instruction traps; each encoding must raise one
#define ILLEGAL(n, enc)             \
test_ ## n:                         \
  li TESTNUM, n;                    \
  li s1, n - 2;                     \
  .word enc;                        \
  addi s1, s1, 1;                   \
  bne s0, s1, fail;

RVTEST_CODE_BEGIN

  li s0, 0

  // both widths
  ILLEGAL( 2, 0x40001033)  // OP: sll with sub's funct7
  ILLEGAL( 3, 0x40001013)  // slli with srai's upper bits
  ILLEGAL( 4, 0x08005013)  // srli with other upper bits
  ILLEGAL( 5, 0x00007003)  // a load of width 7
  ILLEGAL( 6, 0x00004023)  // a store of width 4
  ILLEGAL( 7, 0x00002063)  // a branch with funct3 2
  ILLEGAL( 8, 0x00001067)  // jalr with funct3 1
  ILLEGAL( 9, 0x0000202f)  // an atomic: no A extension

#if __riscv_xlen == 64
  ILLEGAL(10, 0x0200101b)  // slliw by 32 or more
  ILLEGAL(11, 0x0200501b)  // srliw by 32 or more
  ILLEGAL(12, 0x4200501b)  // sraiw by 32 or more
  ILLEGAL(13, 0x0000201b)  // OP-IMM-32 with funct3 2
  ILLEGAL(14, 0x0000203b)  // OP-32 with funct3 2
  ILLEGAL(15, 0x0200103b)  // no mulhw
  ILLEGAL(16, 0x4000103b)  // sllw with subw's funct7
  ILLEGAL(17, 0x31002573)  // mstatush is RV32's
  ILLEGAL(18, 0xb8002573)  // as is mcycleh
#else
  ILLEGAL(10, 0x00003003)  // ld
  ILLEGAL(11, 0x00006003)  // lwu
  ILLEGAL(12, 0x00003023)  // sd
  ILLEGAL(13, 0x02001013)  // slli by 32
  ILLEGAL(14, 0x0000001b)  // addiw
  ILLEGAL(15, 0x0000003b)  // addw
#endif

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
