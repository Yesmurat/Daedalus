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

## With caches

`make coremark-cache` runs the same CoreMark on the SoC with caches
(`cache/cached_soc.sv`): 4 KB instruction and data caches with 16-byte
lines, a 4-entry write buffer, and a main memory that takes 10 cycles to
answer, a write keeping it busy as long:

```
PASS: 600 iterations in 242274799 cycles
CoreMark/MHz: 2.477
```

| Cycles went to | Share |
|---|---|
| instructions | 77.6% |
| load-use stalls | 7.4% |
| write buffer full | 6.6% |
| mispredicted branches | 3.5% |
| instruction-cache misses | 1.8% |
| `jalr` | 1.6% |
| data-cache load misses | 1.6% |

10% slower than single-cycle block RAM. The caches miss rarely - 1.4
instruction and 1.25 data misses per 1000 instructions - and a miss costs
about 16 cycles: 10 to the first word, 3 more for the rest of the line, a
cycle to settle, and sometimes a wait for the bus. The biggest cost is
writing through: CoreMark stores about every tenth instruction, and each
store keeps the memory busy 10 cycles, so the buffer fills.

`make cache-sweep` (`scripts/cache_sweep.py`) maps it out, both caches the
same size:

| Caches (each) | latency 1 | latency 5 | latency 10 | latency 20 |
|---|---|---|---|---|
| 1 KB | 2.615 | 2.520 | 2.246 | 1.755 |
| 2 KB | 2.701 | 2.661 | 2.441 | 1.974 |
| 4 KB | 2.717 | 2.688 | 2.477 | 2.015 |
| 8 KB | 2.739 | 2.727 | 2.533 | 2.085 |
| 16 KB | 2.751 | 2.747 | 2.560 | 2.117 |

At 16 KB CoreMark fits: misses are only the first touch of each line, yet
20-cycle memory still costs 23%, all of it writes. A memory that took
writes in one cycle (a controller with its own write queue; `--write 1`)
would hide them:

| Caches (each) | latency 1 | latency 5 | latency 10 | latency 20 |
|---|---|---|---|---|
| 1 KB | 2.615 | 2.527 | 2.426 | 2.245 |
| 2 KB | 2.701 | 2.667 | 2.625 | 2.544 |
| 4 KB | 2.717 | 2.693 | 2.664 | 2.606 |
| 8 KB | 2.739 | 2.731 | 2.721 | 2.701 |
| 16 KB | 2.751 | 2.751 | 2.751 | 2.751 |

Then size is what matters: 16 KB runs as fast as single-cycle RAM at any
latency, and 1 KB loses 18% at 20 cycles. The default model is the first
table's - the simplest memory, one access at a time - and it says the next
step for this cache is a write-back data cache, or a buffer that merges
stores to the same line.
