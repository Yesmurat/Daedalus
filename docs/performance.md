# Performance

Three benchmarks, simulated in Verilator on the SoC (`bench/`), each
checking its own result:

| | Single-cycle memory | 4 KB caches, 10-cycle memory |
|---|---:|---:|
| [CoreMark](#coremark), CoreMark/MHz | 2.422 | 2.408 |
| [Dhrystone 2.1](#dhrystone), DMIPS/MHz | 1.530 | 1.530 |
| [Embench-IoT 1.0](#embench-iot), score per MHz | 1.06 | 0.86 |

CoreMark and Dhrystone fit in the caches and barely notice them; Embench,
with programs up to 54 KB of code, shows what they cost. The caches here
are 4-way (instructions) and 2-way, write-back (data), 16-byte lines; the
memory takes 10 cycles to answer.

## 64 bits against 32

The core was RV32IM until it went 64-bit (the 32-bit one is at the
`rv32-final` tag). It scored:

| | Single-cycle memory | 4 KB caches, 10-cycle memory |
|---|---:|---:|
| CoreMark/MHz | 2.792 | 2.774 |
| DMIPS/MHz | 1.490 | 1.490 |
| Embench, score per MHz | 0.99 | 0.80 |

Dhrystone and Embench gain from 64 bits (Embench has 64-bit and
floating-point arithmetic done in software). CoreMark loses 13%, and not to
the core: its port holds 32-bit values as `unsigned`, which RV64 must
zero-extend with a pair of shifts - 14% more instructions (255 million
against 223 million for 600 iterations). With that one type `signed`, it's
223 million again and 2.676 CoreMark/MHz; the figures here keep the port
as it is. Most of the rest is the multiply's second cycle.

The design studies below - Phase 7's ideas, cache associativity, size,
latency and write policy, and each step of the core - were measured on the
32-bit core and are marked so. They compare designs against each other;
the 64-bit core hasn't been put through them again.

## CoreMark

`make coremark-cache` runs [CoreMark](https://github.com/eembc/coremark) in
Verilator on the SoC with its memory hierarchy (`soc/cached_soc.sv`,
[the memory system](architecture.md#memory-system)): 4 KB instruction and
data caches with 16-byte lines - the instruction cache 4-way, the data
cache 2-way and write-back - over a main memory that takes 10 cycles to
answer, a write keeping it busy as long (~11 min):

```
Correct operation validated. See README.md for run and reporting rules.

PASS: 600 iterations in 249147665 cycles
CoreMark/MHz: 2.408
```

`make coremark` (~3 min) runs it with single-cycle memory instead - the SoC
`soc/soc.sv`, with single-cycle IMEM and DMEM - for the core's own score,
the bound any memory system approaches:

```
PASS: 600 iterations in 247775811 cycles
CoreMark/MHz: 2.422
```

CoreMark is unmodified (`bench/coremark/`); the port (`bench/port/`) uses
the SoC's cycle timer and UART. GCC 13, `-O2 -march=rv64im -mabi=lp64`, a
valid 10 s run (simulated). CoreMark prints integers only (no libm on bare
metal), so the testbench computes the exact score from its cycle and
iteration counts, and `bench/bench_top.sv` counts where the cycles went,
without touching the core.

### With caches

Where the cycles go:

| Cycles went to | Share |
|---|---|
| instructions | 86.3% |
| load-use stalls | 7.1% |
| mispredicted branches | 3.4% |
| multiplies and divides | 2.3% |
| instruction-cache misses | 0.6% |
| `jalr` mispredicted | 0.2% |
| I/O (the UART, over AXI4-Lite) | 0.1% |
| data-cache misses | 0.0% |

CPI 1.16, 0.6% slower than single-cycle memory. The instruction cache
misses 0.55 times per 1000 instructions, about 12 cycles each: 10 to the
first doubleword, which the pipeline takes as it arrives (early restart),
and the rest of the line behind it. The data cache misses only the first
time each line is touched - about 4,000 cycles in the whole run - and never
writes a dirty line back.

#### Associativity (RV32)

CoreMark/MHz at 10-cycle memory, both caches the same size and
associativity (`WAYS=<n>`), and the default - 4-way instructions, 2-way
data - measured on the 32-bit core before Phase 7's changes:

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
size and memory latency (RV32):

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

#### Write-back against write-through (RV32)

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
| instructions | 86.9% |
| load-use stalls (1 cycle) | 7.2% |
| mispredicted branches (3 cycles) | 3.4% |
| multiplies and divides | 2.3% |
| `jalr` mispredicted (3 cycles) | 0.2% |

CPI 1.15, 92% of branches predicted right. A multiply takes two cycles in
EX and its result comes out of MEM, so it stalls once itself and once more
for an instruction that uses it next: 30% of the load-use stalls wait on a
multiply. A divide takes 66 cycles (34 for the W forms); CoreMark divides
rarely.

#### Each step (RV32)

How the 32-bit core got there:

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
32 1.1%. Phase 7 then took it to 2.792 (below).

### Phase 7: what was tried (RV32)

Each idea was measured before it was kept (`plan.md`): it stays if clock
times work per MHz improves in SKY130, for at most about 10% more area -
on the 32-bit core, at 7.4 ns. Before, it scored 2.750 / 2.728
CoreMark/MHz, 1.392 DMIPS/MHz and Embench 0.97 / 0.77; after, the 32-bit
figures above.

| Idea | Measured | Kept? |
|---|---|---|
| 4-entry return-address stack | CoreMark +1.5%, Dhrystone +7% (returns were 6% of its cycles); 4% more cell area, 7.4 ns still met | yes |
| Bigger counter table, gshare (`bench/studies/bpred_study.cpp`, the benchmarks' branch traces) | at best +1.1% over 21 programs, and CoreMark worse with short histories | no |
| Branch target buffer for other `jalr` | +0.2%: almost every `jalr` is a return | no |
| Shorter multiply-to-use | a third of CoreMark's load-use stalls, near none in most of Embench; chaining MEM's multiply sum (0.6 ns spare) into EX (0.9 ns spare) can't fit 7.4 ns | no |
| Instruction cache: critical word first, early restart | +9.6% with 1 KB caches at 10-cycle memory, +3.4% with 4 KB (21 programs) | yes |
| Next-line instruction prefetcher | -1% to -9% across cache sizes and latencies, FreeRTOS slower too: the bus takes one transaction at a time, so a wrong prefetch holds up the next real miss | no (off; for Phase 10's non-blocking caches) |
| Stride prefetcher for data (`bench/studies/dpref_study.cpp`, load traces) | at most +2.5% with 1 KB caches even if free and always in time, half of it one program; ~3,000 flip-flops | no |
| Data cache early restart | at most +1.8% (1 KB caches, 10-cycle memory) | no |

The step 28 premise was wrong: multiply-to-use is about 31% of CoreMark's
load-use stalls, not most.

### Phase 8: would a deeper pipeline pay?

Splitting a stage buys clock and costs cycles. Before any RTL, the cost
was measured (`plan.md`, step 32): `bench/studies/pipe_study.cpp` replays a
program's instruction trace (`+ITRACE=<file>`, `bench/sim_main.cpp`)
through pipelines of other depths. Its model of today's pipeline counts
the RTL's cycles within 0.00005% on all 21 programs. On RV64, with 1 KB
caches and 10-cycle memory, the mean of CoreMark, Dhrystone and Embench:

| Pipeline | Core alone | With caches | Clock to break even |
|---|---:|---:|---:|
| today's 5 stages | 1 | 1 | 111 MHz |
| redirect a cycle later | +1.2% | +0.9% | 112 MHz |
| a second memory stage | +6.6% | +5.0% | 117 MHz |
| a second fetch stage | +11.3% | +8.1% | 120 MHz |
| both | +17.7% | +12.9% | 125 MHz |
| both, and a second execute stage | +43.1% | +31.3% | 146 MHz |

The break-even clock is for a memory that speeds up with the core. One that
takes the same time in nanoseconds costs a faster core more cycles: the
clocks become 112, 118, 123, 130 and 157 MHz. All against 111 MHz, the
clock then; against today's 117.6 MHz (8.5 ns), each is 6% higher.

Not now. The stages that limit the clock are EX's (forwarding into the ALU,
the multiplier and the address adders; [asic.md](asic.md)), so a second
fetch or memory stage alone buys little, and splitting EX takes back-to-back
instructions with it: it needs 146 MHz or more just to be even. The one path
of its own in MEM, from a CSR instruction to the fetch address, was shortened
without a stage instead.

### Phase 8, again: seven stages with a single-cycle ALU?

A second fetch stage with a branch target buffer (BTB) in the first, so a
taken branch it knows costs nothing; a second memory stage; and a multiply
of three EX cycles instead of two. The ALU stays a cycle, so back-to-back
instructions stay back to back (`bench/studies/pipe_study.cpp`, 2026-12-23;
the core alone, the mean of CoreMark, Dhrystone and Embench):

| Pipeline | Core alone |
|---|---:|
| both extra stages, no BTB | +17.9% |
| with a 16-, 64- or 256-entry BTB | +10.4%, +9.6%, +8.7% |
| 64 entries, and the longer multiply | +11.1% |

It has to run 11% faster to break even: 123 MHz against 111, the clock
then; 131 MHz against today's 117.6.

Then whether the single-cycle ALU can. `bench/studies/ex_block/` builds
EX's loop alone in SKY130: the ID/EX registers, forwarding from five
sources (the seven-stage pipeline's), the operand muxes, the ALU, the branch
compare and the address adder, into EX/MEM. The ALU is today's or one with
a single adder for add, subtract and the compares, of a chosen shape. One
build each, the slowest path into the ALU's result register:

| ALU | Alone | With the multiplier and divider on its operands |
|---|---:|---:|
| today's (`rtl/common/alu.sv`) | 5.28 ns | 7.56 ns |
| one adder, the tools' | 5.27 ns | - |
| one adder, Kogge-Stone | 5.18 ns | - |
| one adder, Sklansky | 5.16 ns | 7.02 ns |

The ALU alone is fast. Its operands' other loads, the multiplier's partial
products above all, cost 2 ns; the multiplier's own first stage is slower
still (7.7 to 7.8 ns, what its third cycle would split). In the whole
pipeline today's ALU takes 8.28 ns, 0.7 ns more than here, for the wiring.
Sklansky's 7.02 ns would so be about 7.7 ns: 129 MHz, 16% faster for 11%
more cycles, 5% in all, for two new stages, a BTB, a longer multiply and
verification and sign-off over again. Not worth it: dual-issue (Phase 9)
next. Since the five stages closed 8.5 ns (117.6 MHz), 129 MHz is only 10%
faster, about 1% slower in all. One build per point, and builds of the same design have differed by
up to 1 ns on a path; the cost with caches wasn't measured (step 32's
caches took about a quarter off it).

### Before dual-issue: a faster divider, the compiler's scheduling

Two cheaper ideas, measured on the core alone (2026-12-23, branch
`cpi-study`).

A divider that retires more quotient bits a cycle (today 1, after a cycle
of setup: 33 cycles in EX for the W forms, 65 for the rest), replayed in
`bench/studies/pipe_study.cpp`, cycles of the whole run:

| Divider | CoreMark | Dhrystone | Embench (mean) |
|---|---:|---:|---:|
| 2 bits a cycle | 0 | -3.8% | -3.3% |
| 3 bits a cycle | 0 | -5.0% | -4.3% |
| 4 bits a cycle | 0 | -5.7% | -4.9% |
| as fast as an add, the bound | 0 | -7.8% | -6.6% |

CoreMark divides nothing; in Embench it's eight programs, soft floating
point and `ud` most (2 bits: `ud` -16%, `st` -10%, `minver` -9%, `wikisort`
-8%, `cubic` -7%), and eleven don't change.

GCC's other pipeline models, the benchmarks rebuilt with each and run in
full (each benchmark's own count; CoreMark, Dhrystone, Embench's geometric
mean; the core alone, then with 1 KB caches at 10-cycle memory):

| Tuning, on top of `-O2` | CoreMark | Dhrystone | Embench |
|---|---:|---:|---:|
| `-mtune=sifive-7-series` | +3.1%, +3.1% | +1.3%, -1.4% | +1.7%, +1.1% |
| `-mtune=thead-c906` | 0, +0.1% | 0, 0 | -0.6%, -0.9% (18 programs) |

Positive is more cycles. The default model (Rocket's: in order, single
issue) already suits the pipeline; SiFive 7's is for a dual-issue core, and
`-fschedule-insns` changes no instruction with either. The C906 model
assumes misaligned accesses are cheap: `nettle-sha256` stores a word at a
misaligned address, which this core traps, so it isn't usable without
`-mstrict-align`. The default stays.

## Dhrystone

`make dhrystone` (~10 s) runs Reinhold Weicker's Dhrystone 2.1
(`bench/dhrystone/`, the author's 1988 C files, unmodified) 50,000 times;
`make dhrystone-cache` through the caches:

```
PASS: Dhrystone 2.1, 50000 runs in 18600086 cycles (372 per run): 1.530 DMIPS/MHz
```

DMIPS/MHz is Dhrystones per second per MHz over 1757, the VAX 11/780's.
Built by the benchmark's rules: GCC 13 `-O2`, each file compiled on its own,
so nothing is inlined across them - figures published with cross-file
inlining run higher. The port (`bench/dhrystone-port/`) answers the run
count Dhrystone asks for, gives its `times()` the cycle counter, and checks
every final value it lists as "should be". It's built with picolibc
(`bench/runtime/`: stdio over the UART, startup, linker script).

Where its cycles go - the one divide a run (34 cycles, a `divw`) costs the
most:

| Cycles went to | Share |
|---|---|
| instructions | 85.0% |
| multiplies and divides | 8.1% |
| load-use stalls | 4.7% |
| mispredicted branches | 2.1% |
| `jalr` mispredicted | 0.0% |

Through the caches it scores the same, 1.530: its whole loop fits in them
(0.06 instruction-cache misses per 1000 instructions).

## Embench-IoT

`make embench` (~15 s on 16 threads) runs [Embench-IoT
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
| aha-mont64 | 1.83 | 1.83 |
| crc32 | 0.85 | 0.85 |
| cubic | 0.79 | 0.50 |
| edn | 0.93 | 0.89 |
| huffbench | 1.25 | 1.13 |
| matmult-int | 1.00 | 0.72 |
| minver | 0.63 | 0.55 |
| nbody | 1.01 | 0.82 |
| nettle-aes | 0.76 | 0.55 |
| nettle-sha256 | 0.92 | 0.43 |
| nsichneu | 1.16 | 0.35 |
| picojpeg | 0.97 | 0.87 |
| qrduino | 1.23 | 1.21 |
| sglib-combined | 1.18 | 1.05 |
| slre | 1.43 | 1.43 |
| st | 1.11 | 1.10 |
| statemate | 2.07 | 1.75 |
| ud | 0.64 | 0.64 |
| wikisort | 1.44 | 1.31 |
| **Score per MHz** | **1.06** (geometric SD 1.36) | **0.86** (geometric SD 1.58) |

With single-cycle memory the core is 6% ahead of the Cortex-M4 per clock:
well ahead on branchy integer code (statemate, slre, wikisort) and on
aha-mont64's 64-bit arithmetic, which RV64 does in single instructions;
behind where the programs divide (ud, minver: 66 cycles for a 64-bit
divide against the Cortex-M4's 2-12 for 32 bits) and in software floating
point (minver, cubic), where Arm's library routines are hand-written
assembly.

The caches cost most where the code is big: nsichneu is 30 KB of
straight-line code, nettle-sha256 and cubic are unrolled or large - against
a 4 KB instruction cache, every pass misses. CoreMark's 12 KB and
Dhrystone's loop never show this; it's what critical word first (Phase 7)
and bigger caches (Phase 8) are for.

## What their checks catch

The benchmarks check their own results, but they measure; they don't
verify. Bugs planted in the core, each alone (on the 32-bit core, when the
benchmarks were added):

| Bug | Dhrystone | Embench |
|---|---|---|
| `slt` compares unsigned | passes | FAIL: cubic, minver, nbody, st (software floating point) |
| `mulhu` takes its second operand as signed | FAIL (hangs: 64-bit division in `printf` uses `mulhu`) | FAIL: aha-mont64 |
| A negative dividend's remainder loses its sign | passes | passes |

None of the programs takes the remainder of a negative number; the
riscv-tests' `rem` cases and `make mdu-test` catch that one
([verification.md](verification.md)). Dhrystone's check of its final
values was also shown to fail when one expected value is wrong.
