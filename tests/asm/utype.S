// U-type instruction tests: lui, auipc.
#include "test_macros.h"

.text
.global _start
_start:

    // --- lui: upper 20 bits placed verbatim, lower 12 bits zeroed ---
    lui  a0, 0x12345
    TEST_CASE 1, a0, 0x12345000

    lui  a0, 0xfffff
    TEST_CASE 2, a0, 0xfffff000

    // --- auipc: result = address of the auipc instruction + (imm << 12) ---
auipc_case3:
    auipc a0, 0
    la    a1, auipc_case3
    TEST_CASE_RR 3, a0, a1

auipc_case4:
    auipc a0, 1
    la    a1, auipc_case4
    li    a2, 0x1000
    add   a1, a1, a2
    TEST_CASE_RR 4, a0, a1

    RVTEST_PASS
