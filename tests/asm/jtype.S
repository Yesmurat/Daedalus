// J-type instruction tests: jal, jalr, exercised together as call/return
// pairs. This checks both that the jump actually redirects control flow
// (the callee only runs, and the caller only resumes at the right spot, if
// targets and link registers are computed correctly) and that jalr's
// rs1+imm addressing works, not just rs1+0.
#include "test_macros.h"

.text
.global _start
_start:

    // --- jal / jalr with a zero-offset return ---
    li   a0, 0
    jal  ra, jal_func1
    j    jal_after1
jal_func1:
    li   a0, 42
    jalr x0, 0(ra)
jal_after1:
    TEST_CASE 1, a0, 42

    // --- jalr with a nonzero register+immediate target ---
    li   a0, 0
    la   t0, jalr_func2
    addi t0, t0, -8
    jalr ra, 8(t0)           // target = (t0 + 8) == jalr_func2
    j    jalr_after2
jalr_func2:
    li   a0, 77
    jalr x0, 0(ra)
jalr_after2:
    TEST_CASE 2, a0, 77

    RVTEST_PASS
