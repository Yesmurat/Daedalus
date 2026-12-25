# Performance

Three benchmarks, simulated in Verilator on the SoC (`bench/`), each
checking its own result. The caches: 4-way instructions, 2-way write-back
data, 16-byte lines.

| | Single-cycle memory | 4 KB caches, 10-cycle memory |
|---|---:|---:|
| [CoreMark](#coremark), CoreMark/MHz | 2.422 | 2.408 |
| [Dhrystone 2.1](#dhrystone), DMIPS/MHz | 1.530 | 1.530 |
| [Embench-IoT 1.0](#embench-iot), score per MHz | 1.06 | 0.86 |

The 32-bit core (the `rv32-final` tag) scored 2.792 / 2.774, 1.490 and
0.99 / 0.80. CoreMark loses 13% at 64 bits to its port, which holds
32-bit values as `unsigned` that RV64 must zero-extend (14% more
instructions); with that type `signed` it scores 2.676.

## CoreMark

`make coremark` (~3 min) runs [CoreMark](https://github.com/eembc/coremark)
with single-cycle memory, the core's own score; `make coremark-cache`
(~11 min) through the caches (`soc/cached_soc.sv`,
[the memory system](architecture.md#memory-system)):

```
PASS: 600 iterations in 247775811 cycles
CoreMark/MHz: 2.422
```

CoreMark is unmodified (`bench/coremark/`); the port
(`bench/coremark-port/`) uses the SoC's timer and UART. GCC 13, `-O2
-march=rv64im -mabi=lp64`. `bench/bench_top.sv` counts where the cycles
go:

| Cycles went to | Core alone | With caches |
|---|---:|---:|
| instructions | 86.9% | 86.3% |
| load-use stalls | 7.2% | 7.1% |
| mispredicted branches (3 cycles) | 3.4% | 3.4% |
| multiplies and divides | 2.3% | 2.3% |
| instruction-cache misses | - | 0.6% |
| `jalr` mispredicted | 0.2% | 0.2% |
| I/O (the UART) | - | 0.1% |

CPI 1.15 alone, 1.16 with caches; 92% of branches predicted right. A
third of the load-use stalls wait on a multiply.

## Design studies

Each measured before it was built, most on the 32-bit core:

| Study | Result |
|---|---|
| Cache ways | direct-mapped 4 KB caches lose 4%; at 1 KB four ways win 8%; 4-way instruction, 2-way data is enough |
| Cache size and latency (`make cache-sweep`) | from 8 KB CoreMark fits; 1 KB caches lose 11% at 20-cycle memory |
| Write-through | 6-23% slower than write-back from 10-cycle memory, as every store waits for memory |
| Branch prediction | static at fetch 1.28x, counters +1.4%; gshare or a bigger table at most +1.1% (`bench/studies/bpred_study.cpp`) |
| Return-address stack | CoreMark +1.5%, Dhrystone +7%: kept |
| Critical word first, early restart | +9.6% with 1 KB caches at 10-cycle memory: kept |
| Next-line prefetch | -1% to -9% with one bus transaction at a time: off |
| Data stride prefetch, data early restart | at most +2.5% and +1.8%: not built (`bench/studies/dpref_study.cpp`) |
| Deeper pipeline (`bench/studies/pipe_study.cpp`) | a second memory and fetch stage cost 13% more cycles with caches, splitting EX 31%: not worth its clock |
| Seven stages, single-cycle ALU (`bench/studies/ex_block/`) | 11% more cycles for about 129 MHz against today's 117.6: not built |
| Divider, 2-4 bits a cycle | Dhrystone -3.8% to -5.7%, Embench -3.3% to -4.9%, CoreMark none |
| GCC's other pipeline models | none better than the default |

## Dhrystone

`make dhrystone` (~10 s) runs Dhrystone 2.1 (`bench/dhrystone/`, the 1988
files, unmodified) 50,000 times; `make dhrystone-cache` through the
caches. Each file is compiled on its own, as the benchmark's rules say, so
nothing is inlined across them.

```
PASS: Dhrystone 2.1, 50000 runs in 18600086 cycles (372 per run): 1.530 DMIPS/MHz
```

DMIPS/MHz is Dhrystones per second per MHz over 1757, the VAX 11/780's.
The port (`bench/dhrystone-port/`) checks every final value Dhrystone
lists, and uses picolibc (`bench/runtime/`). Its one divide a run costs
8% of the cycles.

## Embench-IoT

`make embench` (~15 s) runs [Embench-IoT 1.0](https://github.com/embench/embench-iot)
(`vendor/embench-iot`, unmodified): 19 programs, each scored against an
Arm Cortex-M4 per clock; the suite's score is their geometric mean, above
1 faster than the Cortex-M4 (`scripts/embench.py`).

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
| **Score per MHz** | **1.06** | **0.86** |

Ahead on branchy integer code and 64-bit arithmetic; behind where programs
divide (66 cycles) or use software floating point. Large code (nsichneu,
nettle-sha256, cubic) misses the 4 KB instruction cache on every pass.

## What their checks catch

The benchmarks measure; they don't verify. Of three bugs planted in the
core, Dhrystone caught one and Embench two; the third (a negative
remainder's sign) only the riscv-tests and `make mdu-test` catch
([verification.md](verification.md)).
