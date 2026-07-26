// I-type load instruction tests: lb, lh, lw, lbu, lhu, covering sign/zero
// extension and every byte offset within a word.
#include "test_macros.h"

.text
.global _start
_start:
    la   a0, buf

    lb   a1, 0(a0)              // 0x84 -> sign-extends (negative)
    TEST_CASE 1, a1, 0xffffff84

    lb   a1, 1(a0)              // 0x83 -> sign-extends (negative)
    TEST_CASE 2, a1, 0xffffff83

    lbu  a1, 0(a0)               // 0x84 -> zero-extends
    TEST_CASE 3, a1, 0x00000084

    lh   a1, 0(a0)               // 0x8384 -> sign-extends (negative)
    TEST_CASE 4, a1, 0xffff8384

    lhu  a1, 0(a0)               // 0x8384 -> zero-extends
    TEST_CASE 5, a1, 0x00008384

    lh   a1, 2(a0)               // 0x8182 -> sign-extends (negative)
    TEST_CASE 6, a1, 0xffff8182

    lw   a1, 0(a0)
    TEST_CASE 7, a1, 0x81828384

    la   a0, buf2

    lb   a1, 0(a0)               // 0x04 -> stays positive
    TEST_CASE 8, a1, 0x00000004

    lbu  a1, 3(a0)               // 0x01
    TEST_CASE 9, a1, 0x00000001

    lh   a1, 2(a0)               // 0x0102 -> stays positive
    TEST_CASE 10, a1, 0x00000102

    lw   a1, 0(a0)
    TEST_CASE 11, a1, 0x01020304

    RVTEST_PASS

.data
.align 2
buf:  .word 0x81828384
buf2: .word 0x01020304
