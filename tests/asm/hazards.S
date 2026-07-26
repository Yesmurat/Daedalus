// Pipeline hazard tests: forwarding (EX/MEM and MEM/WB), load-use stalling,
// branch-misprediction flushing, and a load feeding directly into a jalr
// target (stall interacting with a control-flow redirect).
#include "test_macros.h"

.text
.global _start
_start:

    // --- back-to-back R-type dependency: needs EX/MEM forwarding ---
    li   a0, 1
    li   a1, 2
    add  a2, a0, a1          // a2 = 3
    add  a3, a2, a2          // a3 = 6, a2 forwarded straight from EX/MEM
    TEST_CASE 1, a3, 6

    // --- dependency two instructions back: needs MEM/WB forwarding ---
    li   a0, 5
    add  a1, a0, a0          // a1 = 10
    addi a4, x0, 0           // unrelated filler instruction
    add  a2, a1, a1          // a2 = 20, a1 forwarded from MEM/WB
    TEST_CASE 2, a2, 20

    // --- load-use hazard: consuming a just-loaded register must stall ---
    la   a0, hazard_buf
    li   a1, 99
    sw   a1, 0(a0)
    lw   a2, 0(a0)
    add  a3, a2, a2          // immediately uses the load result
    TEST_CASE 3, a3, 198

    // --- branch misprediction flush: the skipped instruction must not retire ---
    li   a5, 0
    li   a0, 1
    li   a1, 1
    beq  a0, a1, hazard_branch_target
    addi a5, a5, 100         // must be squashed
hazard_branch_target:
    addi a5, a5, 1
    TEST_CASE 4, a5, 1

    // --- load-use hazard feeding a branch comparison ---
    la   a0, hazard_buf2
    li   a1, 5
    sw   a1, 0(a0)
    lw   a2, 0(a0)
    li   a6, 0
    beq  a2, a1, hazard_lb_target
    addi a6, x0, 1
    j    hazard_lb_after
hazard_lb_target:
    addi a6, x0, 2
hazard_lb_after:
    TEST_CASE 5, a6, 2

    // --- load-use hazard feeding a jalr target ---
    la   a0, hazard_jalr_target
    la   t1, hazard_jalr_slot
    sw   a0, 0(t1)
    lw   t0, 0(t1)
    li   a7, 0
    jalr ra, 0(t0)           // immediately uses the load result as jalr base
    j    hazard_jalr_after
hazard_jalr_target:
    li   a7, 55
    jalr x0, 0(ra)
hazard_jalr_after:
    TEST_CASE 6, a7, 55

    RVTEST_PASS

.data
.align 2
hazard_buf:      .word 0
hazard_buf2:     .word 0
hazard_jalr_slot: .word 0
