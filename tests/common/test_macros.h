// Self-checking test macros for the RV32I core, modeled on the pass/fail
// signature convention used by upstream riscv-tests: a store of 1 to
// SIGNATURE_ADDR means every check passed, while ((testnum << 1) | 1) means
// TEST_CASE `testnum` failed. sim/sim_main.cpp watches the data-memory write
// bus for exactly this pattern.
//
// x30/x31 are reserved as macro scratch registers - do not use them as the
// "value under test" in a TEST_CASE/TEST_CASE_RR call.
//
// Local label numbering convention (GNU as numeric locals are not scoped to
// macros, so callers must not reuse these): RVTEST_PASS/RVTEST_FAIL's own
// self-loop uses "2", leaving "1" free for TEST_CASE/TEST_CASE_RR's skip
// target. Test files should avoid bare "1:"/"2:" labels of their own and use
// named labels instead.
#ifndef TEST_MACROS_H
#define TEST_MACROS_H

#define SIGNATURE_ADDR 0x1ffc

.macro RVTEST_PASS
    li   x30, SIGNATURE_ADDR
    li   x31, 1
    sw   x31, 0(x30)
2:  j    2b
.endm

.macro RVTEST_FAIL testnum
    li   x30, SIGNATURE_ADDR
    li   x31, ((\testnum << 1) | 1)
    sw   x31, 0(x30)
2:  j    2b
.endm

// Fail with code `testnum` unless `reg` equals the immediate `expected`.
.macro TEST_CASE testnum, reg, expected
    li   x31, \expected
    beq  \reg, x31, 1f
    RVTEST_FAIL \testnum
1:
.endm

// Fail with code `testnum` unless `rega` equals `regb`.
.macro TEST_CASE_RR testnum, rega, regb
    beq  \rega, \regb, 1f
    RVTEST_FAIL \testnum
1:
.endm

#endif // TEST_MACROS_H
