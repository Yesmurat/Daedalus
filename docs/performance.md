# Performance

Three benchmarks, simulated in Verilator on the SoC (`bench/`), each
checking its own result:

| | Single-cycle memory | 4 KB caches, 10-cycle memory |
|---|---:|---:|
| [CoreMark](#coremark), CoreMark/MHz | 2.792 | 2.775 |
| [Dhrystone 2.1](#dhrystone), DMIPS/MHz | 1.490 | 1.490 |
| [Embench-IoT 1.0](#embench-iot), score per MHz | 0.99 | 0.81 |

CoreMark and Dhrystone fit in the caches and barely notice them; Embench,
with programs up to 54 KB of code, shows what they cost. The caches here
are 4-way (instructions) and 2-way, write-back (data), 16-byte lines; the
memory takes 10 cycles to answer.

## Phase 7: what was tried

Each idea was measured before it was kept (`plan.md`): it stays if clock
times work per MHz improves in SKY130, for at most about 10% more area.
The figures above are with what was kept. Before, they were 2.750 / 2.728
CoreMark/MHz, 1.392 DMIPS/MHz and Embench 0.97 / 0.77.

| Idea | Measured | Kept? |
|---|---|---|
| 4-entry return-address stack | CoreMark +1.5%, Dhrystone +7% (returns were 6% of its cycles); 4% more cell area, 7.4 ns still met | yes |
| Bigger counter table, gshare (`bench/bpred_study.cpp`, the benchmarks' branch traces) | at best +1.1% over 21 programs, and CoreMark worse with short histories | no |
| Branch target buffer for other `jalr` | +0.2%: almost every `jalr` is a return | no |
| Shorter multiply-to-use | a third of CoreMark's load-use stalls, near none in most of Embench; chaining MEM's multiply sum (0.6 ns spare) into EX (0.9 ns spare) can't fit 7.4 ns | no |
| Instruction cache: critical word first, early restart | +9.6% with 1 KB caches at 10-cycle memory, +3.4% with 4 KB (21 programs) | yes |
| Next-line instruction prefetcher | -1% to -9% across cache sizes and latencies, FreeRTOS slower too: the bus takes one transaction at a time, so a wrong prefetch holds up the next real miss | no (off; for Phase 10's non-blocking caches) |
| Stride prefetcher for data (`bench/dpref_study.cpp`, load traces) | at most +2.5% with 1 KB caches even if free and always in time, half of it one program; ~3,000 flip-flops | no |
| Data cache early restart | at most +1.8% (1 KB caches, 10-cycle memory) | no |

The step 28 premise was wrong: multiply-to-use is about 31% of CoreMark's
load-use stalls, not most.

## RV64

The same benchmarks on the RV64 core (`make coremark XLEN=64` and so on):

| | Single-cycle memory | 4 KB caches, 10-cycle memory |
|---|---:|---:|
| CoreMark/MHz | 2.422 | 2.409 |
| DMIPS/MHz | 1.530 | 1.530 |
| Embench, score per MHz | 1.06 | 0.87 |

Dhrystone and Embench gain from 64 bits (Embench has 64-bit and
floating-point arithmetic done in software). CoreMark loses 13%, and not to
the core: its port holds 32-bit values as `unsigned`, which RV64 must
zero-extend with a pair of shifts - 14% more instructions (255 million
against 223 million for 600 iterations). With that one type `signed`, it's
223 million again and 2.676 CoreMark/MHz; the figure above keeps the port
as it is. Most of the rest is the multiply's second cycle.

## CoreMark

`make coremark-cache` runs [CoreMark](https://github.com/eembc/coremark) in
Verilator on the SoC with its memory hierarchy (`soc/cached_soc.sv`,
[the memory system](architecture.md#memory-system)): 4 KB instruction and
data caches with 16-byte lines - the instruction cache 4-way, the data
cache 2-way and write-back - over a main memory that takes 10 cycles to
answer, a write keeping it busy as long (~1 min):

```
Correct operation validated. See README.md for run and reporting rules.

PASS: 600 iterations in 216178772 cycles
CoreMark/MHz: 2.775
```

`make coremark` (~40 s) runs it with single-cycle memory instead - the SoC
`soc/soc.sv`, with single-cycle IMEM and DMEM - for the core's own score,
the bound any memory system approaches:

```
PASS: 600 iterations in 214922127 cycles
CoreMark/MHz: 2.792
```

CoreMark is unmodified (`bench/coremark/`); the port (`bench/port/`) uses
the SoC's cycle timer and UART. GCC 13, `-O2 -march=rv32im`, a valid 10 s
run (simulated). CoreMark prints integers only (no libm on bare metal), so
the testbench computes the exact score from its cycle and iteration counts,
and `bench/bench_top.sv` counts where the cycles went, without touching the
core.

### With caches

Where the cycles go:

| Cycles went to | Share |
|---|---|
| instructions | 85.4% |
| load-use stalls | 8.2% |
| mispredicted branches | 3.8% |
| `jalr` (before the return-address stack: now 0.3%) | 1.7% |
| instruction-cache misses | 0.8% |
| data-cache misses | 0.0% |

CPI 1.17, 0.8% slower than single-cycle memory (2.750). The instruction
cache misses 0.63 times per 1000 instructions. The data cache misses only
the first time each line is touched - 3,459 misses in the whole run - and
never writes a dirty line back. A miss costs about 16 cycles: 10 to the
first word, 3 more for the rest of the line, a cycle to settle, sometimes a
wait for the bus.

#### Associativity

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

#### Write-back against write-through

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

### The core alone

With single-cycle memory:

| Cycles went to | Share |
|---|---|
| instructions | 86.1% |
| load-use stalls (1 cycle) | 8.2% |
| mispredicted branches (3 cycles) | 3.9% |
| `jalr` (3 cycles; before the return-address stack: now 0.3%) | 1.8% |
| divides (33 cycles) | 0.0% |

CPI 1.16, 92% of branches predicted right. Load-use stalls are mostly
instructions waiting on a multiply result, which comes out of MEM. Divides
are rare: about 90 in the run.

#### Each step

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

## Dhrystone

`make dhrystone` (~4 s) runs Reinhold Weicker's Dhrystone 2.1
(`bench/dhrystone/`, the author's 1988 C files, unmodified) 50,000 times;
`make dhrystone-cache` through the caches:

```
PASS: Dhrystone 2.1, 50000 runs in 19100107 cycles (382 per run): 1.490 DMIPS/MHz
```

DMIPS/MHz is Dhrystones per second per MHz over 1757, the VAX 11/780's.
Built by the benchmark's rules: GCC 13 `-O2`, each file compiled on its own,
so nothing is inlined across them - figures published with cross-file
inlining run higher. The port (`bench/dhrystone-port/`) answers the run
count Dhrystone asks for, gives its `times()` the cycle counter, and checks
every final value it lists as "should be". It's built with picolibc
(`bench/runtime/`: stdio over the UART, startup, linker script).

Where its cycles go - divides (one a run, 34 cycles each) and `jalr`
(returns) cost the most:

| Cycles went to | Share |
|---|---|
| instructions | 79.9% |
| divides | 7.2% |
| `jalr`: 3 cycles each (before the return-address stack: now 0%) | 5.9% |
| load-use stalls | 5.6% |
| mispredicted branches | 1.3% |

Through the caches it scores 1.391: its whole loop fits in them (0.11
instruction-cache misses per 1000 instructions).

## Embench-IoT

`make embench` (~6 s on 16 threads) runs [Embench-IoT
1.0](https://github.com/embench/embench-iot) (`vendor/embench-iot`, a
submodule, unmodified): 19 programs - cryptography, compression, control,
sorting, matrix and floating-point code. Each verifies its own result; its
score is its speed relative to the reference platform, an Arm Cortex-M4
(STM32F4, GCC 9.2, newlib), and the suite's score the geometric mean of
those, per MHz - above 1 is faster than the Cortex-M4 per clock.
`scripts/embench.py` computes it as Embench's own scripts do. Built as the
reference's speed runs are: `-O2`, function sections, unused ones dropped,
`CPU_MHZ=1`; libraries from picolibc.

| Program | Single-cycle memory | 4 KB caches, 10-cycle memory |
|---|---:|---:|
| aha-mont64 | 0.84 | 0.84 |
| crc32 | 0.79 | 0.79 |
| cubic | 0.47 | 0.22 |
| edn | 1.06 | 1.06 |
| huffbench | 1.35 | 1.25 |
| matmult-int | 1.10 | 0.98 |
| minver | 0.58 | 0.48 |
| nbody | 0.77 | 0.52 |
| nettle-aes | 0.85 | 0.59 |
| nettle-sha256 | 0.93 | 0.40 |
| nsichneu | 1.16 | 0.28 |
| picojpeg | 1.00 | 0.93 |
| qrduino | 1.33 | 1.31 |
| sglib-combined | 1.15 | 1.10 |
| slre | 1.39 | 1.39 |
| st | 0.81 | 0.74 |
| statemate | 1.70 | 1.70 |
| ud | 0.80 | 0.80 |
| wikisort | 1.29 | 1.06 |
| **Score per MHz** | **0.97** (geometric SD 1.36) | **0.77** (geometric SD 1.70) |

With single-cycle memory the core matches the Cortex-M4 per clock overall:
ahead on branchy integer code (statemate, slre, huffbench), behind on
floating point (cubic, minver) - both do it in software, but Arm's library
routines are hand-written assembly - and where the Cortex-M4's single-cycle
multiply and 2-12-cycle divide beat our 2 and 34 cycles.

The caches cost most where the code is big: nsichneu is 30 KB of
straight-line code, nettle-sha256 and cubic are unrolled or large - against
a 4 KB instruction cache, every pass misses. CoreMark's 12 KB and
Dhrystone's loop never show this; it's what the prefetcher and critical
word first (plan.md, Phase 7) and bigger caches (Phase 8) are for.

## What their checks catch

The benchmarks check their own results, but they measure; they don't
verify. Bugs planted in the core, each alone:

| Bug | Dhrystone | Embench |
|---|---|---|
| `slt` compares unsigned | passes | FAIL: cubic, minver, nbody, st (software floating point) |
| `mulhu` takes its second operand as signed | FAIL (hangs: 64-bit division in `printf` uses `mulhu`) | FAIL: aha-mont64 |
| A negative dividend's remainder loses its sign | passes | passes |

None of the programs takes the remainder of a negative number; the
riscv-tests' `rem` cases and `make mdu-test` catch that one
([verification.md](verification.md)). Dhrystone's check of its final
values was also shown to fail when one expected value is wrong.
