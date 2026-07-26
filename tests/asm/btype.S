// B-type branch instruction tests: beq, bne, blt, bge, bltu, bgeu.
// Each case checks both directions (taken vs. not-taken) via which
// fallthrough/target code actually executes, and the signed/unsigned
// comparisons are exercised with operands that differ under the two
// interpretations (e.g. 0xffffffff is "huge" unsigned but -1 signed).
#include "test_macros.h"

.text
.global _start
_start:

    // --- beq ---
    li   a0, 5
    li   a1, 5
    li   a2, 0
    beq  a0, a1, beq_taken
    addi a2, x0, 1
    j    beq_after
beq_taken:
    addi a2, x0, 2
beq_after:
    TEST_CASE 1, a2, 2

    li   a0, 5
    li   a1, 6
    li   a2, 0
    beq  a0, a1, beq_taken2
    addi a2, x0, 1
    j    beq_after2
beq_taken2:
    addi a2, x0, 2
beq_after2:
    TEST_CASE 2, a2, 1

    // --- bne ---
    li   a0, 5
    li   a1, 6
    li   a2, 0
    bne  a0, a1, bne_taken
    addi a2, x0, 1
    j    bne_after
bne_taken:
    addi a2, x0, 2
bne_after:
    TEST_CASE 3, a2, 2

    li   a0, 5
    li   a1, 5
    li   a2, 0
    bne  a0, a1, bne_taken2
    addi a2, x0, 1
    j    bne_after2
bne_taken2:
    addi a2, x0, 2
bne_after2:
    TEST_CASE 4, a2, 1

    // --- blt (signed) ---
    li   a0, -1
    li   a1, 1
    li   a2, 0
    blt  a0, a1, blt_taken
    addi a2, x0, 1
    j    blt_after
blt_taken:
    addi a2, x0, 2
blt_after:
    TEST_CASE 5, a2, 2

    li   a0, 1
    li   a1, -1
    li   a2, 0
    blt  a0, a1, blt_taken2
    addi a2, x0, 1
    j    blt_after2
blt_taken2:
    addi a2, x0, 2
blt_after2:
    TEST_CASE 6, a2, 1

    // --- bge (signed) ---
    li   a0, 1
    li   a1, -1
    li   a2, 0
    bge  a0, a1, bge_taken
    addi a2, x0, 1
    j    bge_after
bge_taken:
    addi a2, x0, 2
bge_after:
    TEST_CASE 7, a2, 2

    li   a0, -1
    li   a1, 1
    li   a2, 0
    bge  a0, a1, bge_taken2
    addi a2, x0, 1
    j    bge_after2
bge_taken2:
    addi a2, x0, 2
bge_after2:
    TEST_CASE 8, a2, 1

    // --- bltu (unsigned) ---
    li   a0, 1
    li   a1, 0xffffffff
    li   a2, 0
    bltu a0, a1, bltu_taken
    addi a2, x0, 1
    j    bltu_after
bltu_taken:
    addi a2, x0, 2
bltu_after:
    TEST_CASE 9, a2, 2

    li   a0, 0xffffffff
    li   a1, 1
    li   a2, 0
    bltu a0, a1, bltu_taken2
    addi a2, x0, 1
    j    bltu_after2
bltu_taken2:
    addi a2, x0, 2
bltu_after2:
    TEST_CASE 10, a2, 1

    // --- bgeu (unsigned) ---
    li   a0, 0xffffffff
    li   a1, 1
    li   a2, 0
    bgeu a0, a1, bgeu_taken
    addi a2, x0, 1
    j    bgeu_after
bgeu_taken:
    addi a2, x0, 2
bgeu_after:
    TEST_CASE 11, a2, 2

    li   a0, 1
    li   a1, 0xffffffff
    li   a2, 0
    bgeu a0, a1, bgeu_taken2
    addi a2, x0, 1
    j    bgeu_after2
bgeu_taken2:
    addi a2, x0, 2
bgeu_after2:
    TEST_CASE 12, a2, 1

    RVTEST_PASS
