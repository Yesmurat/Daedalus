# Performance: CoreMark

`make coremark` runs [CoreMark](https://github.com/eembc/coremark) on the
SoC in Verilator (~40 s):

```
Correct operation validated. See README.md for run and reporting rules.

PASS: 600 iterations in 218128404 cycles
CoreMark/MHz: 2.751
CoreMark:     46.42 at 16.875 MHz
```

It's the iCEBreaker SoC at its 16.875 MHz, with bigger memories (32 KB
IMEM, 16 KB DMEM) since CoreMark doesn't fit the UP5K's block RAM - the
same single-cycle RAM, so the cycle count is the board's. CoreMark is
unmodified (`bench/coremark/`); the port (`bench/port/`) uses the SoC's
cycle timer and UART. GCC 13, `-O2 -march=rv32im`, a valid 10 s run
(simulated). CoreMark prints integers only (no libm on bare metal), so the
testbench computes the exact score from its cycle and iteration counts.

## Where the cycles go

`bench/bench_top.sv` counts pipeline events without touching the core:

| Cycles went to | Share |
|---|---|
| instructions | 86.2% |
| load-use stalls (1 cycle) | 8.2% |
| mispredicted branches (3 cycles) | 3.8% |
| `jalr` (3 cycles) | 1.8% |
| divides (33 cycles) | 0.0% |

CPI 1.16, 92% of branches predicted right. Load-use stalls are mostly
instructions waiting on a multiply result, which comes out of MEM. Divides
are rare: about 90 in the run.

## Each step

| | CoreMark/MHz | CPI | Branches predicted right |
|---|---|---|---|
| RV32I, no branch prediction | 0.819 | 1.64 | - |
| + static prediction at fetch | 1.049 | 1.28 | 75.1% |
| + per-branch 2-bit counters | 1.064 | 1.26 | 77.4% |
| **+ M extension** | **2.751** | **1.16** | **92.0%** |

Without prediction, taken branches took 31% of the cycles; backward
branches are taken 85% of the time, so the static rule fits. The counters
added little on RV32I because 90% of the remaining mispredicts were in
libgcc's software multiply (`__mulsi3`), one of them testing a multiplier
bit every iteration - data no predictor can learn. `__mulsi3` was most of
the run (about 30 million loop iterations); hardware multiply removed it,
for 2.6x the CoreMark/MHz.
