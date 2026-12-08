# Plan

Where Daedalus goes next, in order. Efforts are rough, in working time;
most phases span several sessions. Each phase ends on its own branch and
merge.

## Done means

Every phase, before its merge:

- `make test`, `rand-test`, `stall-test`, `cache-test`, `mdu-test`: pass,
  cycle counts unchanged unless the phase means to change them (then
  measured and explained)
- `spike-check`, `arch-test-check`: match; `formal`: all checks pass
- planted bugs in the new logic, each caught (or shown equivalent)
- a SKY130 run: timing, area, DRC/LVS; CoreMark/MHz, with and without
  caches
- docs, figures and README updated; CI green

Two ASIC flows: `make asic` (the pipeline alone, ~15 min) as the fast loop,
and the full chip with SRAM macros (30-60 min a run) for sign-off.

## Phase 0: prep (2-3 h)

1. Fix the `dcache.sv` line Yosys can't parse (a `return` with `?:`).
2. De-risk the SRAM macros: one `sky130_sram_1rw1r_128x256_8` in a tiny
   design through ORFS, DRC and LVS. If it can't be signed off, Phase 1
   falls back to 1 KB flip-flop caches (+~0.5 day).

## Phase 1: caches through SKY130 (1.5-2.5 days)

Decided: 4 KB caches on two 4 KB `128x256` macros (1.44 mm²); tags, valid
and LRU in flip-flops; peripherals on chip; if 137 MHz doesn't hold, cheap
fixes first (e.g. a 2-way I-cache, -0.26% CoreMark), then step the clock
down.

3. Put each cache's data arrays behind a wrapper: the behavioral model in
   simulation, the macro on the chip (all ways of a word in one 128-bit
   row, byte masks for per-way writes). Cycle counts must not change.
4. A chip top: `core.sv`, the peripherals, pins for the main-memory bus,
   UART, LEDs, clock and reset.
5. ORFS config for the chip: macro files, placement, power, constraints.
   First full run.
6. Timing closure (several 30-60 min runs).
7. DRC/LVS with the macros: exclusions or waivers for the bit cells, the
   macros as black boxes for LVS. The riskiest step.
8. All tests on the routed chip netlist, with main memory outside.

## Phase 2: XLEN parameterization (2-3 h)

9. One `XLEN` parameter through the core, the caches and the bus, instead
   of ~290 hard-coded 32-bit widths. `XLEN=32` stays identical, bit for bit.

## Phase 3: RV64 (1-2 days)

RV64 comes before the structural rewrites: adding width later to a
dual-issue forwarding network or an out-of-order core costs more than a
second configuration in CI. `XLEN=32` stays the default for development and
the ASIC; RV64 gets its own CI job.

10. RV64I: `ld`, `sd`, `lwu`, the word instructions (`addw`, `slliw`, ...),
    6-bit shift amounts.
11. RV64M: a 64-bit multiplier, probably with a third stage to keep the
    clock; a 64-step divider, or 2 bits a cycle; `mulw`, `divw`, ...
12. 64-bit CSRs: no upper-half counter CSRs, `mcause`'s interrupt bit at
    63, `misa`.
13. Caches and bus at 64 bits; the data cache's SRAM mapping is redone (the
    flow setup carries over).
14. Verification for RV64: `rv64ui/um/mi`, the RV64 arch tests, Spike at
    `rv64im`, riscv-formal at 64 bits (2-4x slower), CoreMark for the
    64-bit ABI.
15. A SKY130 run of the RV64 configuration (roughly twice the area).

Decision at the start: the divider's speed (1 or 2 bits a cycle).

## Phase 4: scalar polish (1-2 days)

Better prediction pays off more once the pipeline is deeper (Phase 5).

16. A return-address stack: predicts `jalr` returns (1.8% of CoreMark's
    cycles).
17. A branch target buffer and history-based counters (gshare or similar):
    at mispredicts (3.9%). Sized by measurement against area.
18. Experiment: a shorter multiply-to-use latency (most of the 8.2% of
    load-use stalls). Kept only if it doesn't cost the clock more than it
    saves in cycles.

## Phase 5: deeper pipeline (2-4 days, an experiment)

19. Split the stages that limit the clock (forwarding, ALU, data access)
    into a 7-8 stage pipeline. Keep it only if CoreMark per second (clock
    times CoreMark/MHz) improves in SKY130; else document why and revert.

Decision at the start: the target stage count, from a timing study.

## Phase 6: dual-issue in-order (a week or more)

20. Trace study first: replay CoreMark's instruction stream through a
    pairing model to measure how often two instructions can issue
    together, and which pairing rules matter.
21. 64-bit fetch and two decoders; the instruction cache's rows are remapped
    for 64-bit fetch.
22. A register file with 4 read and 2 write ports, a second ALU, forwarding
    across both lanes, pairing and hazard rules, in-order completion.
23. riscv-formal with two retire channels (NRET=2).

Decision after step 20: the pairing rules, and whether the measured gain
justifies the area.

## Phase 7: out-of-order (weeks)

A new core alongside the in-order one, not an edit of it, written
`XLEN`-parameterized from the start.

24. Register renaming, a reorder buffer, issue queues, a load/store queue.
25. Non-blocking caches.
26. riscv-formal on the in-order retirement.

Decisions at the start: issue width, window sizes, which units it shares
with the in-order core.

## Not in this plan

Linux-class features (S-mode, an MMU, the A extension), which are what
RV64 mostly pays off for; the C extension; multicore.
