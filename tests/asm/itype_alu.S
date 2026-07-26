// I-type ALU instruction tests: addi, slti, sltiu, xori, ori, andi, slli, srli, srai.
#include "test_macros.h"

.text
.global _start
_start:

    // --- addi ---
    li   a0, 10
    addi a1, a0, 15
    TEST_CASE 1, a1, 25

    li   a0, 10
    addi a1, a0, -20        // negative immediate sign-extension
    TEST_CASE 2, a1, 0xfffffff6

    // --- slti (signed) ---
    li   a0, -5
    slti a1, a0, 0
    TEST_CASE 3, a1, 1

    li   a0, 5
    slti a1, a0, 0
    TEST_CASE 4, a1, 0

    // --- sltiu (unsigned) ---
    li    a0, 0xffffffff
    sltiu a1, a0, 1
    TEST_CASE 5, a1, 0

    li    a0, 0
    sltiu a1, a0, 1
    TEST_CASE 6, a1, 1

    // --- xori / ori / andi ---
    li   a0, 0x0f0f0f0f
    xori a1, a0, -1          // xor with all-ones immediate == bitwise not
    TEST_CASE 7, a1, 0xf0f0f0f0

    li   a0, 0xf0f0f000
    ori  a1, a0, 0x0f0
    TEST_CASE 8, a1, 0xf0f0f0f0

    li   a0, 0xffffffff
    andi a1, a0, 0x0ff
    TEST_CASE 9, a1, 0x000000ff

    li   a0, 0xffffffff
    andi a1, a0, -1           // negative immediate sign-extension
    TEST_CASE 10, a1, 0xffffffff

    // --- slli / srli / srai ---
    li   a0, 1
    slli a1, a0, 31
    TEST_CASE 11, a1, 0x80000000

    li   a0, 0x80000000
    srli a1, a0, 31
    TEST_CASE 12, a1, 1

    li   a0, 0x80000000
    srai a1, a0, 31           // arithmetic: sign-extends
    TEST_CASE 13, a1, 0xffffffff

    li   a0, 2
    srai a1, a0, 1            // positive: same as srli
    TEST_CASE 14, a1, 1

    RVTEST_PASS
