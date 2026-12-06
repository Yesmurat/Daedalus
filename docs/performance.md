# Performance: CoreMark

`make coremark-cache` runs [CoreMark](https://github.com/eembc/coremark) in
Verilator on the SoC with its memory hierarchy (`cache/cached_soc.sv`,
[the memory system](architecture.md#memory-system)): 4 KB instruction and
data caches with 16-byte lines - the instruction cache 4-way, the data
cache 2-way and write-back - over a main memory that takes 10 cycles to
answer, a write keeping it busy as long (~1 min):

```
Correct operation validated. See README.md for run and reporting rules.

PASS: 600 iterations in 219934057 cycles
CoreMark/MHz: 2.728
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
| instructions | 85.4% |
| load-use stalls | 8.2% |
| mispredicted branches | 3.8% |
| `jalr` | 1.7% |
| instruction-cache misses | 0.8% |
| data-cache misses | 0.0% |

CPI 1.17, 0.8% slower than single-cycle memory (2.750). The instruction
cache misses 0.63 times per 1000 instructions. The data cache misses only
the first time each line is touched - 3,459 misses in the whole run - and
never writes a dirty line back. A miss costs about 16 cycles: 10 to the
first word, 3 more for the rest of the line, a cycle to settle, sometimes a
wait for the bus.

### Associativity

CoreMark/MHz at 10-cycle memory, both caches the same size and
associativity (`WAYS=<n>`), and the default - 4-way instructions, 2-way
data:

| Caches (each) | direct-mapped | 2-way | 4-way | 4-way I, 2-way D |
|---|---|---|---|---|
| 1 KB | 2.386 | 2.475 | 2.574 | 2.564 |
| 2 KB | 2.598 | 2.650 | 2.656 | 2.657 |
| 4 KB | 2.637 | 2.721 | 2.728 | **2.728** |
| 8 KB | 2.720 | 2.750 | 2.750 | 2.750 |

Direct-mapped 4 KB caches lost 4%: data misses took 2.4% of the cycles,
instruction misses 1.7%, and 0.64 dirty lines per 1000 instructions went
back to memory, each doubling its miss's cost. Two ways remove the data
misses but the first touches - lines that had been evicting each other
from the same slot - and four ways take the instruction misses from 0.84 to
0.63 per 1000. Past two ways the data cache gains nothing (4-way data:
2.721 with a 2-way instruction cache), so it stays 2-way. The smaller the
cache, the more the ways matter: at 1 KB four ways win 8%.

`make cache-sweep` (`scripts/cache_sweep.py`) maps the default against
size and memory latency:

| Caches (each) | latency 1 | latency 5 | latency 10 | latency 20 |
|---|---|---|---|---|
| 1 KB | 2.676 | 2.625 | 2.564 | 2.451 |
| 2 KB | 2.713 | 2.688 | 2.657 | 2.597 |
| 4 KB | 2.741 | 2.735 | 2.728 | 2.713 |
| 8 KB | 2.750 | 2.750 | 2.750 | 2.750 |
| 16 KB | 2.750 | 2.750 | 2.750 | 2.750 |

From 8 KB CoreMark fits: misses are only the first touch of each line, and
it runs as fast as on single-cycle RAM at any latency. 1 KB caches lose 11%
at 20 cycles (direct-mapped ones lost 20%).

### Write-back against write-through

With `WBACK=0` the data cache writes through instead, every store going to
memory through a 4-entry write buffer:

| Caches (each) | latency 1 | latency 5 | latency 10 | latency 20 |
|---|---|---|---|---|
| 1 KB | 2.685 | 2.635 | 2.411 | 1.943 |
| 2 KB | 2.715 | 2.686 | 2.479 | 2.022 |
| 4 KB | 2.741 | 2.733 | 2.540 | 2.092 |
| 8 KB | 2.750 | 2.747 | 2.560 | 2.116 |
| 16 KB | 2.750 | 2.747 | 2.560 | 2.116 |

Every store keeps the memory busy for the full latency, so at 10 cycles and
more the buffer fills and the pipeline waits on it: 6.8% of the cycles at
4 KB and 10 cycles, eight times both caches' misses. Even 16 KB caches lose
23% at 20 cycles. Write-back sends memory only the lines evicted dirty -
none, at 4 KB - and wins from 10 cycles up. At 1 and 5 cycles the two are
within 0.4%; write-through is slightly ahead only with the smallest caches,
where a store miss costs it nothing while write-back fetches the line.

How long a write keeps the memory busy is a modeling choice; the default
is the simplest memory, one access at a time. If it took writes in one
cycle (`--write 1`, a controller with its own write queue), write-through
would match write-back - 2.713 at 4 KB and 20 cycles - and write-back
would gain at most 1.0%.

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
