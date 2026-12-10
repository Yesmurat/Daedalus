/*
Shared by the interrupt tests (tests/irq/): the SoC's timer and interrupt
registers (soc/soc_io.sv), which the test top (rtl/top.sv) has too.

The environment's trap vector (tests/env/m/riscv_test.h) uses t5 and t6
before it reaches a test's mtvec_handler, so code that can be interrupted
leaves those two alone.
*/
#ifndef IRQ_H
#define IRQ_H

#define MTIME      0x40010000
#define MTIMEH     0x40010004
#define MTIMECMP   0x40010008
#define MTIMECMPH  0x4001000c
#define MSIP       0x40020000
#define IRQ_EN     0x40020004

// mcause's interrupt bit is its top one
#define INTERRUPT  (1 << (__riscv_xlen - 1))
#define CAUSE_MSI  (INTERRUPT | 3)
#define CAUSE_MTI  (INTERRUPT | 7)
#define CAUSE_MEI  (INTERRUPT | 11)

// mtimecmp = mtime + delta (delta in a register; mtime's high word assumed
// zero). The low word goes to its maximum first, so the compare never sees
// a value that's too small on the way (the privileged spec's sequence).
#define TIMER_IN(delta, tmp1, tmp2) \
  li tmp1, MTIMECMP;                \
  li tmp2, -1;                      \
  sw tmp2, 0(tmp1);                 \
  li tmp1, MTIMECMPH;               \
  sw zero, 0(tmp1);                 \
  li tmp1, MTIME;                   \
  lw tmp2, 0(tmp1);                 \
  add tmp2, tmp2, delta;            \
  li tmp1, MTIMECMP;                \
  sw tmp2, 0(tmp1);

// mtimecmp = maximum: no timer interrupt
#define TIMER_OFF(tmp1, tmp2) \
  li tmp1, MTIMECMPH;         \
  li tmp2, -1;                \
  sw tmp2, 0(tmp1);           \
  li tmp1, MTIMECMP;          \
  sw tmp2, 0(tmp1);

#endif
