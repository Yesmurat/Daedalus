/*
Minimal model_test.h target adaptation for riscv-arch-test (old-framework-3.x,
riscv-test-suite/rv32i_m/I - the base integer suite only, see
tests/riscv-arch-test/README.md for why).

Upstream's own example target files (riscof-plugins/rv32/.../env/model_test.h)
assume either Spike's HTIF tohost/fromhost mechanism or a real trap handler
for RVMODEL_HALT, neither of which this core has. arch_test.h itself only
emits CSR/trap-handler code when rvtest_mtrap_routine is defined (see its
own INSTANTIATE_MODE_MACRO/RVTEST_INIT_GPRS/RVTEST_GOTO_MMODE guards) - left
undefined here, so the base I-extension tests compile down to plain
integer/load/store code, same as this core actually implements.

RVMODEL_HALT just stores to a fixed address (like tests/env/riscv_test.h's
SIGNATURE_ADDR convention) that sim/sim_main.cpp watches for in arch-test
mode to know the run is done and dump the [begin_signature, end_signature)
region it's been shadowing from the data-memory write bus. HALT_ADDR sits
at the very top of the data window (tests/env/arch_test_link.ld), as far as
possible from where the signature region grows from the bottom, so a large
test's data can't collide with it.
*/
#ifndef _COMPLIANCE_MODEL_H
#define _COMPLIANCE_MODEL_H

// the top of the data region (arch_test_link*.ld)
#if __riscv_xlen == 64
#define HALT_ADDR 0x8000fffc
#else
#define HALT_ADDR 0x80009ffc
#endif

#if XLEN == 64
  #define ALIGNMENT 3
#else
  #define ALIGNMENT 2
#endif

#define RVMODEL_DATA_SECTION

#define RVMODEL_BOOT

#define RVMODEL_HALT              \
  li   x31, HALT_ADDR;            \
  sw   x0, 0(x31);                \
1:  j 1b

#define RVMODEL_DATA_BEGIN                \
  RVMODEL_DATA_SECTION                    \
  .align ALIGNMENT;                       \
  .global begin_signature; begin_signature:

#define RVMODEL_DATA_END                  \
  .align ALIGNMENT;                       \
  .global end_signature; end_signature:

#define RVMODEL_IO_INIT
#define RVMODEL_IO_WRITE_STR(_R, _STR)
#define RVMODEL_IO_CHECK()
#define RVMODEL_IO_ASSERT_GPR_EQ(_S, _R, _I)
#define RVMODEL_IO_ASSERT_SFPR_EQ(_F, _R, _I)
#define RVMODEL_IO_ASSERT_DFPR_EQ(_D, _R, _I)

#define RVMODEL_SET_MSW_INT
#define RVMODEL_CLEAR_MSW_INT
#define RVMODEL_CLEAR_MTIMER_INT
#define RVMODEL_CLEAR_MEXT_INT

#endif // _COMPLIANCE_MODEL_H
