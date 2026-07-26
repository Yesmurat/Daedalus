// S-type store instruction tests: sb, sh, sw, focusing on the design's
// per-byte write-enable logic (partial-word stores must not disturb
// neighboring bytes or the adjacent word).
#include "test_macros.h"

.text
.global _start
_start:
    la   a0, buf
    la   a3, buf2

    li   a1, 0x11223344
    sw   a1, 0(a0)
    lw   a2, 0(a0)
    TEST_CASE 1, a2, 0x11223344

    li   a1, 0xff
    sb   a1, 1(a0)               // byte[1]: 0x33 -> 0xff
    lw   a2, 0(a0)
    TEST_CASE 2, a2, 0x1122ff44

    li   a1, 0x00
    sb   a1, 0(a0)               // byte[0]: 0x44 -> 0x00
    lw   a2, 0(a0)
    TEST_CASE 3, a2, 0x1122ff00

    li   a1, 0xbeef
    sh   a1, 2(a0)               // halfword[3:2]: 0x1122 -> 0xbeef
    lw   a2, 0(a0)
    TEST_CASE 4, a2, 0xbeefff00

    li   a1, 0xcc
    sb   a1, 3(a0)               // byte[3]: 0xbe -> 0xcc
    lw   a2, 0(a0)
    TEST_CASE 5, a2, 0xccefff00

    lw   a2, 0(a3)               // adjacent word must be untouched
    TEST_CASE 6, a2, 0x5a5a5a5a

    RVTEST_PASS

.data
.align 2
buf:  .word 0
buf2: .word 0x5a5a5a5a
