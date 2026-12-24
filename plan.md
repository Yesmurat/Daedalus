# Plan

Where Daedalus goes next, in order: from an embedded core toward a
high-performance, Linux-capable one. Efforts are rough, in working time;
most phases span several sessions. Each phase ends on its own branch and
merge.

## Done means

Every phase, before its merge:

- `make test`, `rand-test`, `stall-test`, `cache-test`, `mdu-test`: pass,
  cycle counts unchanged unless the phase means to change them (then
  measured and explained)
- `spike-check`, `arch-test-check`: match; `formal`: all checks pass
- the FreeRTOS demo runs (from Phase 1 on)
- planted bugs in the new logic, each caught (or shown equivalent)
- a SKY130 run: timing, area, DRC/LVS; and ASAP7 from Phase 8 on
- CoreMark/MHz, with and without caches; DMIPS/MHz and Embench from
  Phase 2 on
- docs, figures and README updated; CI green

Two ASIC flows: `make asic` (the pipeline alone, ~15 min) as the fast loop,
and the full chip (the core with its caches; longer runs) for sign-off.

## Phase 0: prep (2-3 h)

1. Fix the `dcache.sv` line Yosys can't parse (a `return` with `?:`).
2. De-risk the SRAM macros: one `sky130_sram_1rw1r_128x256_8` in a tiny
   design through ORFS, DRC and LVS (`asic/studies/sram_probe/`). Done; result: not
   usable as shipped. The power grid closed (after patching the LEF's power
   pins), but the LEF's obstructions miss real metal, so routing shorts
   into the macro, and the macro's own cells fail the DRC deck (bit cells
   and periphery). Decided: flip-flop caches in Phase 4.

## Phase 1: FreeRTOS (0.5-1 day)

No hardware changes needed: machine-mode traps, `ecall`, `mstatus`
interrupt masking and the machine timer are all there. A real RTOS then
runs through every later phase.

Decided:
- the FreeRTOS kernel (MIT) as a submodule, `vendor/freertos`, pinned to
  V11.3.3 (the latest release); our port, config, demo and Makefile in a
  new top-level `rtos/`;
- no C library: the toolchain has none, so a small shim in the repo
  (`memcpy`, `memset`, `memcmp`, `strlen`, minimal `string.h`/`stdlib.h`);
- the simulation harness in `bench/` generalized now: one runner for any
  program on the SoC, with or without caches, stopping on a `PASS`/`FAIL`
  line from the UART - CoreMark, FreeRTOS and Phase 2 all use it.

3. The port: FreeRTOS's generic RISC-V GCC port (machine timer, no chip
   extensions); `FreeRTOSConfig.h` (clock from the SoC's `CLK_HZ`, tick
   rate, `mtime` at 0x4001_0000, `mtimecmp` at 0x4001_0008, heap);
   startup pointing `mtvec` (direct mode) at `freertos_risc_v_trap_handler`;
   a linker script (constants in DMEM, DMEM's first 16 bytes left out, as
   for CoreMark), DMEM sized for the heap and stacks.
4. A demo: tasks, queues, semaphores, software timers and the tick, with
   output over the UART.
5. A test (`make rtos-test`): the demo on the simulated SoC, with
   single-cycle memory and through the caches, through the generalized
   runner, its output checked; in CI.

Done: FreeRTOS passes with and without caches, with no hardware changes;
the demo also drives the UART by interrupt, and 7 planted bugs (4 in the
RTL) all fail it (docs/verification.md). The runner's cycle counters now
count traps, interrupts and `mret` (CoreMark has none: its results are
unchanged). The demo's code is 28 KB of IMEM's 32 KB at `-O2`.

Later, not required: an interrupt controller (PLIC) for more than one
external interrupt; a `wfi` that gates the clock; user mode and PMP to
isolate tasks.

## Phase 2: more benchmarks (1 day)

CoreMark alone is one program. Every later microarchitecture decision is
measured on all three.

Decided:
- Dhrystone 2.1, the author's original C files, vendored unmodified in
  `bench/dhrystone/` (from netlib); our port beside them;
- Embench-IoT 1.0 (the latest release; 2.0 is still a release candidate)
  as a submodule, `vendor/embench-iot` (GPL-3.0, kept apart from our code);
- a C library: Ubuntu's picolibc (`picolibc-riscv64-unknown-elf`), since
  Embench needs libm (sqrt, cos, pow...) and Dhrystone printf, scanf,
  strcpy and malloc. CoreMark and FreeRTOS stay as they are.

6. Dhrystone: `make dhrystone`, DMIPS/MHz, built by the standard rules
   (no inlining across its files) so it compares with published numbers.
7. Embench-IoT: its 19 programs on the SoC, with and without caches; the
   score relative to its reference core, and a per-program table.
8. Both in CI's summary, and in `docs/performance.md`, next to CoreMark.

Done: Dhrystone 1.392 DMIPS/MHz (1.391 through the caches); Embench-IoT
0.97 per MHz with single-cycle memory, 0.77 through the 4 KB caches - its
big programs (nsichneu, nettle-sha256, cubic) miss the instruction cache
on every pass, which CoreMark and Dhrystone never show. Their own checks
caught 2 of 3 planted core bugs (docs/performance.md). Embench's largest
program needs 54 KB of code: the benchmark SoC's IMEM is now 64 KB.

## Phase 3: AXI4 bus interface (2-3 days)

A standard bus at the core's boundary, so Daedalus can drop into other
SoCs and use existing memory controllers and IP. AXI4 for its bursts (line
fills, write-backs) and multiple outstanding transactions (non-blocking
caches, Phase 10; the L2, Phase 14). Before the SKY130 chip, so the chip's
pins are AXI from the start.

Decided:
- two masters, as Rocket and BOOM have: AXI4 for cacheable memory (line
  fills and write-backs as bursts) and AXI4-Lite for uncached I/O; the
  peripherals become AXI4-Lite slaves (no interconnect or APB bridge), so
  an I/O access never waits behind a cache fill;
- protocol checking with our own properties - assertions in Verilator,
  and the same rules proven on the masters with SymbiYosys; no download;
- an error response (SLVERR, DECERR) to an I/O access raises a load or
  store access fault; one to a line fill or write-back is flagged by the
  assertions, and trapped once the memory-region table exists (Phase 13);
- the single-cycle-memory systems (the riscv-tests top, the benchmark
  SoC) stay, with one dual-ported RAM and one address map instead of IMEM
  and DMEM, so they share the unified memory's behaviour.

9. The arbiter's port to main memory becomes an AXI4 master: line fills
   and write-backs as bursts, word writes (write-through) as single beats.
10. The main-memory model, the test tops and the cached SoC on AXI4; the
    peripherals behind a bridge. Cycle counts change only by the protocol's
    own handshakes, measured. Main memory becomes one array with one
    address map: today every system splits it into an instruction and a
    data array (even sim/mainmem.sv, by `req_inst`), so code can't be read
    as data or written as data. Then `fence.i` (Zifencei): write the data
    cache's dirty lines back and invalidate the instruction cache, so
    written code runs. The linker scripts lose their workarounds
    (constants copied to DMEM, DMEM's first 16 bytes left out).
11. Protocol checking: assertions on every AXI transaction in simulation,
    and formal properties for the interface if an open property set fits
    (third-party; ask before downloading).
12. Docs: the core's interface and how to integrate it.

Done: one memory and one address map everywhere (cycle counts unchanged);
`fence.i`, caught in tests where riscv-tests' own `fence_i` can't (a test
of ours, and code written in the random cache traffic); AXI4 and AXI4-Lite
at the core's edge, adding no cycles to a miss (CoreMark 2.728; +4 cycles,
its timer reads); an I/O access refused is an access fault. Checkers on
both links in every cached simulation, with a memory that pushes back;
both masters proven at any depth - which found the I/O port could send an
access twice (`docs/verification.md#axi`). `docs/integration.md`.

## Phase 4: caches through SKY130 (1-2 days)

Decided (after Phase 0): the caches' arrays in flip-flops, standard cells
only, 1 KB each by default (CoreMark 2.564 at 10-cycle memory, against 2.728
with 4 KB); peripherals on chip; if 135 MHz doesn't hold, cheap fixes first
(e.g. a 2-way I-cache), then step the clock down. SRAM macros come back
in Phase 8 (step 30), first thing after Phase 7.

13. Area and timing of the cache arrays in flip-flops at 1 and 2 KB each
    (2 KB: CoreMark 2.657); pick the size. Cycle counts must not change.
14. A chip top: `core.sv`, the peripherals, pins for the AXI4 bus,
    UART, LEDs, clock and reset.
15. ORFS config for the chip: a die sized for the arrays, constraints.
    First full run.
16. Timing closure (longer runs: ~20,000 more flip-flops at 1 KB).
17. DRC and LVS: the standard sign-off, as for the pipeline today.
18. All tests and the FreeRTOS demo on the routed chip netlist, with main
    memory outside.

Open, for a chip that's actually fabricated: main memory can't be on the
die, so it's an off-chip RAM over few pins - e.g. QSPI PSRAM or HyperRAM,
behind an AXI4 controller on the chip. Its latency (tens of cycles and
more) is what makes the caches, and the prefetcher (Phase 7), matter.
Decided when a shuttle run is in view.

Done. `soc/chip.sv` at 1 KB each, 117.6 MHz (8.5 ns), 2.84 mm² of core,
113,700 cells; DRC and LVS clean, the tests and FreeRTOS pass on the routed
netlist with the RTL's cycle counts. To close: placement density 0.45
(routing congestion in the arrays) and a one-hot way select in both caches.
135 MHz didn't hold; the 2-way I-cache wasn't needed to meet 8.5 ns and
wasn't taken (`docs/asic.md#the-chip`).

## Phase 5: XLEN parameterization (2-3 h)

19. One `XLEN` parameter through the core, the caches and the bus, instead
    of ~290 hard-coded 32-bit widths. `XLEN=32` stays identical, bit for
    bit.

Done: `XLEN` runs from `core` and `riscv` down to every module with
data-wide signals; instructions stay 32 bits. `XLEN=32` is the same
hardware: Yosys proves it equivalent to the netlists from before - the
pipeline (plain, with RVFI, and with riscv-formal's ALTOPS) and the core
with caches of 32 to 128 bytes, write-back and write-through (bigger arrays
are too much for the prover). Anything but 32 stops elaboration. Left for
Phase 6, where an `XLEN=64` lint warns: store byte lanes (pipeline, data
cache, I/O port), the instruction cache picking from a 64-bit word, `misa`
and the counters' upper-half CSRs. Also not 64-bit yet, though lint is
quiet: the load extension's lanes, address alignment checks, the `W`
instructions.

## Phase 6: RV64 (1-2 days)

RV64 comes before the structural rewrites: adding width later to a
dual-issue forwarding network or an out-of-order core costs more than a
second configuration in CI. `XLEN=32` stays the default for development and
the ASIC; RV64 gets its own CI job.

20. RV64I: `ld`, `sd`, `lwu`, the word instructions (`addw`, `slliw`, ...),
    6-bit shift amounts.
21. RV64M: a 64-bit multiplier, probably with a third stage to keep the
    clock; a 64-step divider, or 2 bits a cycle; `mulw`, `divw`, ...
22. 64-bit CSRs: no upper-half counter CSRs, `mcause`'s interrupt bit at
    63, `misa`.
23. Caches and bus at 64 bits; the data cache's arrays widen.
24. Verification for RV64: `rv64ui/um/mi`, the RV64 arch tests, Spike at
    `rv64im`, riscv-formal at 64 bits (2-4x slower), the benchmarks and
    FreeRTOS for the 64-bit ABI.
25. A SKY130 run of the RV64 configuration (roughly twice the area).

Decided: the divider stays at a quotient bit a cycle (64 steps; 32 for the
`W` forms); the RV64-only riscv-tests, `rv64um` and the RV64 I and M arch
tests are vendored at the commits already pinned; step 25 is the pipeline
alone, the chip staying RV32.

Done: `make test XLEN=64` and the rest (`docs/verification.md#64-bits`). A
multiply takes a second cycle in EX; `XLEN=32` stayed the same hardware,
proven. The RV64 pipeline in SKY130: 111 MHz, 49,800 cells (2.3 times
RV32's), DRC and LVS clean, its netlist passing the tests. CoreMark 2.390
per MHz, 13% under RV32's, from zero-extending the port's `unsigned` 32-bit
values. riscv-formal's register check goes to depth 15 at RV64, not 25; not
proven at 64 bits: the AXI masters. Addresses are 64 bits everywhere, cache
tags too.

## Phase 7: scalar polish (2-3 days)

Better prediction pays off more once the pipeline is deeper (Phase 8).

26. A return-address stack: predicts `jalr` returns (1.8% of CoreMark's
    cycles).
27. A branch target buffer and history-based counters (gshare or similar):
    at mispredicts (3.9%). Sized by measurement against area.
28. Experiment: a shorter multiply-to-use latency (most of the 8.2% of
    load-use stalls). Kept only if it doesn't cost the clock more than it
    saves in cycles.
29. The memory side, as modern cores do it: a next-line instruction
    prefetcher (instruction-cache misses are 5.6% of the FreeRTOS demo's
    cycles; sequential fetch is easy to predict), then a stride prefetcher
    for data if it pays; and critical word first with early restart - a
    fill returns the missed word first and the pipeline goes on while the
    rest of the line arrives. Measured with CoreMark, the FreeRTOS demo and
    Embench, at several memory latencies.

Decided: a feature stays if clock times work per MHz improves in SKY130 and
it adds at most about 10% to the pipeline's area; all of step 29 is in; the
phase ends with an RV64 chip built with these, signed off (DRC, LVS) and
tested at gate level.

Done (`docs/performance.md#phase-7-what-was-tried`). Kept: a 4-entry
return-address stack (CoreMark 2.750 to 2.792, Dhrystone 1.392 to 1.490
DMIPS/MHz, 4% more area, 7.4 ns still met) and critical word first with
early restart in the instruction cache (+9.6% at 1 KB caches and 10-cycle
memory). Measured and not built: gshare and a bigger table, a BTB, a shorter
multiply-to-use (a third of CoreMark's load-use stalls, not most; it can't
fit the cycle), a data stride prefetcher and data early restart (at most
+2.5% and +1.8%). Built and turned off: the next-line instruction
prefetcher, slower everywhere while the bus takes one transaction at a time.
The RV64 chip with these: 10.5 ns (95 MHz), 2.02 mm die, DRC and LVS clean,
the tests and FreeRTOS passing on its routed netlist with the RTL's cycle
counts.

## Phase 8: SRAM caches, then a deeper pipeline (1-2 weeks)

SRAM first (decided after Phase 7): in the RV64 chip the 1 KB caches in
flip-flops are three quarters of its area and power (31,100 flip-flops
against the pipeline's 4,900; 1.64 mm² of cells against 0.44; 273 mW
against 72) and part of what sets its clock. The deeper pipeline's timing
study needs the real cache access time, so it comes after.

30. SRAM caches (the bundled macros failed in Phase 0, see
    `asic/studies/sram_probe/`), with one of:
    - efabless's OpenRAM SKY130 macros: used in real tape-outs on shuttle
      runs, with abstracts that were actually signed off; real SRAM bit
      cells, so Magic/Netgen sign-off, which knows them;
    - the DFFRAM generator: RAMs from standard cells, densely placed - no
      custom bit cells, so the standard DRC/LVS works; denser than
      synthesized flip-flops, less than real SRAM.
    Both caches' data and tag arrays in it; cache access in its own
    pipeline stage(s) if the RAM's access time needs it. Back to 4 KB
    caches or more. The chip rebuilt and signed off (DRC, LVS, gate-level).
31. ASAP7: the same RTL through ORFS's predictive 7 nm kit, as a second
    measuring stick for clock speed on a modern node (not manufacturable;
    SKY130 stays the real target). Reported from here on.
32. Split the stages that limit the clock (forwarding, ALU, data access)
    into a 7-8 stage pipeline. Keep it only if performance (clock times
    CoreMark/MHz, and the other benchmarks) improves in SKY130; else
    document why and revert.

Decisions at the start: for step 30, efabless's OpenRAM macros or DFFRAM
(both third-party downloads); for step 32, the target stage count, from a
timing study.

Decided (step 30): the L1 caches in standard-cell RAM from OpenROAD's
`generate_ram` (in the ORFS image; DFFRAM's approach: a flop or latch per
bit, tristate read lines, clock-gated words, regular placement), each array
hardened as a macro of its own. Not OpenRAM SRAM for L1: the macros
(`vendor/sky130_sram_macros`, efabless's, added) are characterized only by
an analytical model (1.8 ns), and measured on silicon they work only below
34 MHz (OpenRAM's SKY130 test chip; the chip runs at 95). They're kept for
the L2 (Phase 14), where a slow multi-cycle memory is normal.

Done (step 30, 1 KB caches): each cache array a macro (`asic/ram`,
`rtl/cache/cache_ram.sv`), the chip with them (`RAMS=1`) signed off at
10.5 ns like the flip-flop chip, at 13% less area and 69% less power
(docs/asic.md, RAM caches). Along the way the generator's read was changed
from tristate lines (5.9 ns) to and-or trees with stronger cells, the AXI4
master's outputs registered (a cycle per bus request, under 1% of every
benchmark), and the chip built with a 1.2 ns setup margin, the gap measured
between the timing repair's wire estimate and detail routing. Still open:
4 KB caches in macros, and the cache access in its own stage if they need
it.

Done (2026-12-11, its own branch): RV32 dropped - the last commit with it
tagged `rv32-final`. `XLEN` stays the width's name, fixed at 64: the
32-bit branches, the RV32 test suites, CI's second job and the `64`-suffixed
build directories went, and the bus masters' proofs became 64-bit. Not the
same netlist: the CSR unit had kept unreachable logic for the RV32-only
CSRs at 64 bits; the pipeline and both chips were rebuilt and signed off
again (docs/asic.md), the pipeline and the flip-flop chip now with a 1.0 ns
repair margin: at 0.5 they missed 9 and 10.5 ns by 0.17 and 0.27 ns.

Power measured (2026-12-12, branch `power`): `make -C asic power` runs
CoreMark on the routed RAM chip and reports power from its simulated
activity - 82.9 mW of standard cells against 69.6 at default activity, three
quarters of it clocking flip-flops, most of which keep their value (the
register file alone about 18 mW with its share of the clock tree). Register
file clock gating did not result in significantly reduced power consumption:
82.9 mW before, 79.7 mW after (the same CoreMark measurement on the RAM chip).

Frequency first (2026-12-13, branch `short-tags`). A clock sweep: the
pipeline alone missed 8 ns by 0.05 ns; the SoC with caches built from RAM
macros missed 9.5 and 9.0 ns by 0.04 and 0.05 ns, its worst path the data
tag RAM through the 55-bit compare. The caches now store 32-bit physical
addresses: tags of 24 and 23 bits instead of 56 and 55, and an access above
4 GB is an access fault (load, store or instruction). Both SoC builds are
signed off at 9.0 ns, 111 MHz (docs/asic.md): with caches built from RAM
macros +0.10 ns, 1.300 mm², 98.7 mW of standard cells running CoreMark;
with caches built from flip-flops +0.54 ns, 1.464 mm². The SoC now reaches
the core's own limit, so the decoupled miss stall was dropped: its worst
path is the core's, from a CSR instruction in MEM through the trap redirect
to the fetch address, as in the pipeline alone. More clock from here takes
a deeper pipeline (step 32). The SoC with caches built from RAM macros had
three antenna violations left after routing (two in its 10.5 ns build,
unnoticed then); asic/chip/antenna.tcl repairs them in six more rounds, for
0.06 ns of its slack.
The design studies in docs/performance.md stay as measured, on RV32.

Step 32's study (2026-12-17, branches `deep-pipe-study` and `trap-path`): no
deeper pipeline now. Replayed over the 21 benchmarks' traces, a second
memory stage costs 5% more cycles, a second fetch stage 8%, both 13%, and a
second execute stage on top 31% (docs/performance.md): the last, the only
one that splits the stage limiting the clock, must reach 146 MHz to break
even. Instead the trap path was shortened where it stood: illegal CSR
accesses are found in ID, not MEM, at no cost in cycles. All three designs
are signed off again at 9.0 ns: with caches built from RAM macros +0.62 ns
(placement density 0.40 now), 1.290 mm², 97.1 mW of standard cells running
CoreMark; with caches built from flip-flops +0.48 ns, 1.456 mm²; the
pipeline alone +0.53 ns. EX limits all three.

Seven stages with a single-cycle ALU (2026-12-23, branch
`seven-stage-study`, no core RTL changed): a second fetch stage with a
64-entry BTB, a second memory stage and a three-cycle multiply cost 11% more
cycles, and EX's loop alone in SKY130 (bench/studies/ex_block) puts the
pipeline at about 129 MHz with a Sklansky adder in the ALU: 5% net. Not
built; dual-issue next (docs/performance.md).

Before dual-issue, two cheaper studies (2026-12-23, branch `cpi-study`): a
divider of 2 bits a cycle saves 3.3% of Embench's cycles and 3.8% of
Dhrystone's (4 bits: 4.9% and 5.7%), CoreMark none; GCC's other pipeline
models are no better than the default (docs/performance.md).

Signed off at 8.5 ns, 117.6 MHz (2026-12-24, branch `signoff-8p5`): the
SoC with caches built from RAM macros +0.06 ns, with hold repair aiming
0.3 ns past (at 0 the reroute left 42 paths, AXI read data into the
instruction data RAMs, up to 0.11 ns short), 1.306 mm², 104 mW of standard
cells running CoreMark; the pipeline alone +0.25 ns. The SoC with caches
built from flip-flops missed 8.5 ns (-0.11 ns, -0.21 at placement density
0.40) and stays signed off at 9.0 ns. At 117.6 MHz the seven-stage
pipeline's 129 MHz no longer pays for its 11% more cycles.

## Phase 9: dual-issue in-order (a week or more)

33. Trace study first: replay the benchmarks' instruction streams through a
    pairing model to measure how often two instructions can issue
    together, and which pairing rules matter.
34. 64-bit fetch and two decoders; the instruction cache's arrays widen
    for 64-bit fetch.
35. A register file with 4 read and 2 write ports, a second ALU, forwarding
    across both lanes, pairing and hazard rules, in-order completion.
36. riscv-formal with two retire channels (NRET=2).

Decision after step 33: the pairing rules, and whether the measured gain
justifies the area.

## Phase 10: out-of-order (weeks)

A new core alongside the in-order one, not an edit of it, written
`XLEN`-parameterized from the start.

37. Register renaming, a reorder buffer, issue queues, a load/store queue.
38. Non-blocking caches.
39. riscv-formal on the in-order retirement.

Decisions at the start: issue width, window sizes, which units it shares
with the in-order core.

## Phase 11: C extension (2-3 days)

40. 16-bit instructions: an expander in fetch, instructions straddling
    words (and cache lines), `mepc`/jump targets at 2-byte alignment,
    misaligned-target exceptions removed.
41. Code size measured with Embench; I-cache miss rates before and after.

## Phase 12: floating point, F and D (a week or more)

42. An FPU: add, multiply, fused multiply-add, divide and square root,
    conversions, compares; the floating-point register file and `fcsr`.
43. Verification: the F/D riscv-tests and arch tests, Spike; formal
    coverage is limited (riscv-formal has no FP checks), so heavier random
    testing against a reference model (e.g. Berkeley SoftFloat).

Decision at the start: pipelined or iterative divide and square root.

## Phase 13: Linux-capable (weeks)

44. The A extension (atomics, LR/SC), for synchronization.
45. Supervisor mode, user mode, trap delegation, and the S-mode CSRs.
46. An MMU: Sv39 page tables, TLBs, a page-table walker; `sfence.vma`.
47. Physical memory attributes: a region table saying which addresses are
    memory (cacheable, executable) and which are I/O (uncached, no
    execution, no speculation) - replacing the address check in `core.sv`
    that bypasses the caches for peripherals today. Accesses outside every
    region fault, as Linux and OpenSBI expect.
48. A Linux boot in simulation (OpenSBI, a minimal kernel and root
    filesystem): RV64GC with the phases before.

## Phase 14: L2 cache (several days)

49. A shared L2 behind both L1s, with a wider bus to main memory;
    measured with the benchmarks against a slower memory model.

## Phase 15: multicore (weeks)

50. Two or more cores with cache coherence (a snooping or directory
    protocol), atomics across cores, and SMP FreeRTOS or Linux.

## Not in this plan

Vector (V), bit-manipulation (B) and other extensions; hypervisor mode;
debug-module support (JTAG).
