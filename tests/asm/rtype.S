// R-type ALU instruction tests: add, sub, and, or, xor, sll, srl, sra, slt, sltu.
#include "test_macros.h"

.text
.global _start
_start:

    // --- add ---
    li   a0, 5
    li   a1, 7
    add  a2, a0, a1
    TEST_CASE 1, a2, 12

    li   a0, 0x7fffffff     // add overflow wraps, no trap
    li   a1, 1
    add  a2, a0, a1
    TEST_CASE 2, a2, 0x80000000

    // --- sub ---
    li   a0, 12
    li   a1, 5
    sub  a2, a0, a1
    TEST_CASE 3, a2, 7

    li   a0, 0
    li   a1, 1
    sub  a2, a0, a1
    TEST_CASE 4, a2, 0xffffffff

    // --- and / or / xor ---
    li   a0, 0xf0f0f0f0
    li   a1, 0x0f0f0f0f
    and  a2, a0, a1
    TEST_CASE 5, a2, 0

    or   a2, a0, a1
    TEST_CASE 6, a2, 0xffffffff

    li   a0, 0xaaaaaaaa
    li   a1, 0xffffffff
    xor  a2, a0, a1
    TEST_CASE 7, a2, 0x55555555

    // --- sll (shift amount from low 5 bits of rs2) ---
    li   a0, 1
    li   a1, 4
    sll  a2, a0, a1
    TEST_CASE 8, a2, 16

    li   a0, 1
    li   a1, 35             // 35 mod 32 == 3
    sll  a2, a0, a1
    TEST_CASE 9, a2, 8

    // --- srl (logical) / sra (arithmetic) ---
    li   a0, 0x80000000
    li   a1, 4
    srl  a2, a0, a1
    TEST_CASE 10, a2, 0x08000000

    sra  a2, a0, a1
    TEST_CASE 11, a2, 0xf8000000

    li   a0, 16
    li   a1, 2
    sra  a2, a0, a1
    TEST_CASE 12, a2, 4

    // --- slt (signed) / sltu (unsigned) ---
    li   a0, -1
    li   a1, 1
    slt  a2, a0, a1
    TEST_CASE 13, a2, 1

    slt  a2, a1, a0
    TEST_CASE 14, a2, 0

    sltu a2, a0, a1         // 0xffffffff < 1 (unsigned) -> false
    TEST_CASE 15, a2, 0

    sltu a2, a1, a0         // 1 < 0xffffffff (unsigned) -> true
    TEST_CASE 16, a2, 1

    RVTEST_PASS
