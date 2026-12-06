# Performance: CoreMark

`make coremark-cache` runs [CoreMark](https://github.com/eembc/coremark) in
Verilator on the SoC with its memory hierarchy (`cache/cached_soc.sv`,
[the memory system](architecture.md#memory-system)): 4 KB instruction and
data caches with 16-byte lines, the data cache write-back, over a main
memory that takes 10 cycles to answer, a write keeping it busy as long
(~1 min):

```
Correct operation validated. See README.md for run and reporting rules.

PASS: 600 iterations in 227553518 cycles
CoreMark/MHz: 2.637
```

`make coremark` (~40 s) runs it with single-cycle memory instead - the SoC
`soc/soc.sv`, with 32 KB IMEM and 16 KB DMEM - for the core's own score,
the bound any memory system approaches:

```
PASS: 600 iterations in 218186001 cycles
CoreMark/MHz: 2.750
```

CoreMark is unmodified (`bench/coremark/`); the port (`bench/port/`) uses
the SoC's cycle timer and UART. GCC 13, `-O2 -march=rv32im`, a valid 10 s
run (simulated). CoreMark prints integers only (no libm on bare metal), so
the testbench computes the exact score from its cycle and iteration counts,
and `bench/bench_top.sv` counts where the cycles went, without touching the
core.

## With caches

Where the cycles go:

| Cycles went to | Share |
|---|---|
| instructions | 82.6% |
| load-use stalls | 7.9% |
| mispredicted branches | 3.7% |
| data-cache misses | 2.4% |
| `jalr` | 1.7% |
| instruction-cache misses | 1.7% |

CPI 1.21, 4% slower than single-cycle memory (2.750). Per 1000
instructions the caches miss 1.4 times each, and 0.64 dirty lines are written back. A clean miss
costs about 16 cycles - 10 to the first word, 3 more for the rest of the
line, a cycle to settle, sometimes a wait for the bus - and one that evicts
a dirty line about twice that.

`make cache-sweep` (`scripts/cache_sweep.py`) maps it out, both caches the
same size:

| Caches (each) | latency 1 | latency 5 | latency 10 | latency 20 |
|---|---|---|---|---|
| 1 KB | 2.597 | 2.499 | 2.386 | 2.189 |
| 2 KB | 2.690 | 2.648 | 2.598 | 2.503 |
| 4 KB | 2.706 | 2.675 | 2.637 | 2.564 |
| 8 KB | 2.738 | 2.730 | 2.720 | 2.701 |
| 16 KB | 2.750 | 2.750 | 2.750 | 2.750 |

At 16 KB CoreMark fits: misses are only the first touch of each line, and
it runs as fast as on single-cycle RAM at any latency. 1 KB caches lose 20%
at 20 cycles.

### Write-back against write-through

With `WBACK=0` the data cache writes through instead, every store going to
memory through a 4-entry write buffer:

| Caches (each) | latency 1 | latency 5 | latency 10 | latency 20 |
|---|---|---|---|---|
| 1 KB | 2.614 | 2.519 | 2.245 | 1.754 |
| 2 KB | 2.701 | 2.661 | 2.441 | 1.974 |
| 4 KB | 2.717 | 2.687 | 2.476 | 2.015 |
| 8 KB | 2.738 | 2.727 | 2.532 | 2.085 |
| 16 KB | 2.750 | 2.747 | 2.560 | 2.116 |

Every store keeps the memory busy for the full latency, so at 10 cycles and
more the buffer fills and the pipeline waits on it: 6.6% of the cycles at
4 KB and 10 cycles, more than both caches' misses. Even 16 KB caches lose
23% at 20 cycles. Write-back sends memory only the lines evicted dirty -
0.64 per 1000 instructions at 4 KB - and wins from 10 cycles up. At 1 and 5
cycles write-through is slightly ahead, up to 4 KB: there a store miss
costs it nothing, while write-back fetches the line.

How long a write keeps the memory busy is a modeling choice; the default
is the simplest memory, one access at a time. If it took writes in one
cycle (`--write 1`, a controller with its own write queue), write-through
would come close to write-back - 2.605 at 4 KB and 20 cycles - and
write-back would gain at most 1.7%.

## The core alone

With single-cycle memory:

| Cycles went to | Share |
|---|---|
| instructions | 86.1% |
| load-use stalls (1 cycle) | 8.2% |
| mispredicted branches (3 cycles) | 3.9% |
| `jalr` (3 cycles) | 1.8% |
| divides (33 cycles) | 0.0% |

CPI 1.16, 92% of branches predicted right. Load-use stalls are mostly
instructions waiting on a multiply result, which comes out of MEM. Divides
are rare: about 90 in the run.

### Each step

| | CoreMark/MHz | CPI | Branches predicted right |
|---|---|---|---|
| RV32I, no branch prediction | 0.819 | 1.64 | - |
| + static prediction at fetch | 1.049 | 1.28 | 75.1% |
| + per-branch 2-bit counters | 1.064 | 1.26 | 77.4% |
| + M extension | 2.751 | 1.16 | 92.0% |
| **128 counters instead of 256** | **2.750** | **1.16** | **92.0%** |

Without prediction, taken branches took 31% of the cycles; backward
branches are taken 85% of the time, so the static rule fits. The counters
added little on RV32I because 90% of the remaining mispredicts were in
libgcc's software multiply (`__mulsi3`), one of them testing a multiplier
bit every iteration - data no predictor can learn. `__mulsi3` was most of
the run (about 30 million loop iterations); hardware multiply removed it,
for 2.6x the CoreMark/MHz. Halving the counter table, to save 10,000 µm²
in SKY130 (about 5% of the core), cost 0.04%; 64 counters would cost 0.8%,
32 1.1%.
