# Verification

Independent checks, all open source, all but Spike in CI:

| | What it checks | Command |
|---|---|---|
| [riscv-tests](#riscv-tests) | 91 self-checking test programs: 53 base integer (`fence_i` included), 13 M, 15 machine-mode, and 10 of ours - 5 interrupt, an access fault, `fence.i`, reserved encodings, illegal CSR accesses, returns | `make test` |
| [Randomized initial state](#randomized-initial-state) | the same, with every unreset flop and RAM word random | `make rand-test` |
| [Slow memory](#slow-memory) | the same, with both memories stalling at random | `make stall-test` |
| [Caches](#caches) | the same through caches; the caches alone under random traffic; their replacement policy against a model | `make cache-test` |
| [Spike](#spike) | the full retirement trace against the reference simulator | `make spike-check` |
| [riscv-arch-test](#riscv-arch-test) | 56 signature tests (base integer + M) against Spike | `make arch-test-check` |
| [riscv-formal](#formal-verification) | every instruction against the ISA spec, for every program, to 25 cycles, and with stalling memory | `make formal` |
| [Multiplier/divider](#multiplier-and-divider) | the M arithmetic against a C++ model | `make mdu-test` |
| [AXI](#axi) | the core's AXI4 and AXI4-Lite masters: checkers on both links in every cached simulation; proofs of both, any depth | `make formal-axi` |
| [FreeRTOS](#freertos) | a real-time OS on the SoC: context switches, the tick, interrupts in and out of critical sections, with and without caches | `make rtos-test` |
| [RAM macros](#ram-macros) | each cache RAM macro's netlist against `cache_ram.sv`'s model; DRC and LVS on each macro and on the chip with them | `make -C sim/ram`, `make -C asic/ram check` |
| [The chip](#the-chip) | the tests and FreeRTOS on `soc/chip.sv`, judged from its pins, main memory outside - RTL, and the routed netlist | `make chip-rtl-test`, `chip-test` |

Plus gate-level simulation of synthesized netlists - see
[Gate-level netlists](#gate-level-netlists) (`make synth-test`) and
[asic.md](asic.md#checks) (`make asic-test`).

Every check was also shown to fail on a bug planted on purpose - otherwise
a passing check could be checking nothing. The counts of tests a planted bug
fails are from when each check was added: until Phase 8 that was mostly
at 32 bits (RV32, now at the `rv32-final` tag), with fewer tests.

## riscv-tests

`make test` builds the Verilator simulator, assembles every vendored
`rv64ui`, `rv64um` and `rv64mi` test and ours, and runs them - 91:

```
add          PASS (501 cycles)
...
remu         PASS (367 cycles)
```

`tests/riscv-tests/isa/` holds unmodified upstream files - see
[tests/riscv-tests/README.md](../tests/riscv-tests/README.md) for what's
vendored, what's left out and why. Tests signal completion by storing to
`SIGNATURE_ADDR` (`0x80002ffc`): `1` for pass, `(testnum << 1) | 1` for the
failing check. `sim/sim_main.cpp` watches for that store and reports PASS,
FAIL or TIMEOUT. Tests link at `0x80000000`, the core's reset vector.

The environments are this project's. `tests/env/riscv_test.h`, for
`rv64ui` and `rv64um`, is minimal. `tests/env/m/riscv_test.h`, for
`rv64mi` and the interrupt tests, is upstream's `env/p` one - a trap
vector that takes the tests' `ecall` as pass/fail and hands other traps to
a test's handler - reporting through `SIGNATURE_ADDR` instead of HTIF.
Two `rv64mi` tests are left out, for extensions the core doesn't have:
`breakpoint` (debug triggers) and `pmpaddr` (PMP). The other 15 cover CSR
access, illegal instructions, `ecall`/`ebreak`, misaligned accesses and
jump targets (the misaligned load and store tests emulate them in a trap
handler), `mret`, and the counters.

### fence.i

Upstream's `fence_i` stores instructions into code it then runs, after a
`fence.i`. Ubuntu 24.04's assembler (GNU as 2.42) encodes the wrong
register in a store to a numeric local label (`sh a0, 2f, t0` stores
`a4`), so `tests/Makefile` builds it from a copy with its two such labels
named - the vendored file is unmodified. It writes code the core hasn't
fetched yet, though, so a core that doesn't fetch again after a `fence.i`
passes it; `tests/fencei/fence_i_next.S`, ours, overwrites the instruction
right behind the `fence.i`, already fetched (and cached) when the store
runs. With caches, the randomized test below goes further.

### Interrupts

`tests/irq/` are ours: riscv-tests has no interrupt tests. The test top
has the SoC's timer and interrupt registers (`soc/soc_io.sv`), and they
check that each interrupt (timer, software, external) is held off while
disabled and taken once enabled, with the right `mcause`, `mstatus` and
`mepc`; that a timer set in the future doesn't come early; vectored
`mtvec`; and that interrupts are precise: `irq_stress` runs a workload of
divides, multiplies, loads, stores, load-use pairs and mispredicting
branches undisturbed, then with the timer interrupting it every 100-163
cycles - a hundred times or more - and must get exactly the same registers
and memory. They run in every configuration below too: random stalls,
random initial state, through caches.

Planted bugs in the trap logic, and what catches them:

| Bug | Caught by |
|---|---|
| Interrupts taken with `mstatus.MIE` off | all 5 interrupt tests |
| `mepc` on an interrupt the committed instruction's PC (it runs twice) | `irq_software`, `irq_stress` |
| A trapping instruction still writing back | `ma_addr`, `ma_fetch` |
| A misaligned store still writing memory | `ma_addr` |
| `mret` not restoring `MIE` | `irq_timer`, `irq_vectored`, `irq_stress` |
| The instruction in EX not squashed by a trap | 12 tests |
| An interrupt taken in the cycle of a CSR write, which it then undoes | `irq_software` |
| Vectored `mtvec` ignored | `irq_vectored` |
| `minstret` not counting | `instret_overflow` |
| Unimplemented CSRs not trapping | formal's `csr_ill` checks (no test noticed then; `csr_illegal` does now) |

The CSR-write one was a gap: no test caught it until `irq_software`
gained a case that disables interrupts just as one arrives.

**Illegal CSR accesses** are found in ID since Phase 8
(`rtl/common/csr_check.sv`). `tests/decode/csr_illegal.S`, ours, tries 21
accesses: CSRs that don't exist, some next to ones that do, every form of
write to a read-only one, and the reads of read-only ones that are legal.
Spike agrees with it. The check was also compared with the logic it
replaced over all 32,768 combinations of address, operation and zero
source: no difference. 21 bugs planted in it and around it, one at a time:

| Bug | Caught by |
|---|---|
| Writes to read-only CSRs allowed: all, `csrrw` from `x0`, or set and clear | `csr_illegal` only |
| A counter, its event or `mconfigptr` missing, or an address next to one accepted (6 bugs) | `csr_illegal` only |
| The illegal access not raised, raised with the wrong cause, or every address accepted | `csr_illegal`, `reserved` |
| Read-only told by one address bit instead of two | `csr_illegal`, `instret_overflow` |
| `mip`, `minstret` or `mtval` missing | `irq_timer`; `instret_overflow`; 4 tests |
| Reads of read-only CSRs trapping; the wrong instruction bits | 23 tests |
| Any instruction checked as if it were a CSR one | every test |
| A trapping instruction still writing its CSR | nothing |

The last looks harmless: every trap raised before MEM is of an instruction
that writes no CSR, or whose CSR doesn't exist or is read-only. All 26 of
formal's CSR checks tried pass with it, and the gate stays as a guard.

`io_fault` is ours too: a load and a store outside the peripherals' map
must trap as access faults, with `mtval` the address, the load writing
nothing - from the peripherals' own decode without caches, from the
AXI4-Lite slave's DECERR with them. Planted: the I/O port ignoring an
error answer fails it in all fifteen cache configurations.

The test list comes from the directories, so vendoring a test adds it. To
debug one, dump a waveform:

```
SIM_VCD=/tmp/add.vcd sim/obj_dir/Vtop +TESTNAME=add +MEM=tests/build/add.hex
```

## Randomized initial state

The register file and most pipeline data fields aren't reset, and Verilator
starts everything at zero by default - which could hide a dependence on it.
`make rand-test` builds a simulator where all of it starts random
(`--x-initial unique`) and runs every test under seeds 1-3 (`RAND_SEEDS`):

```
seed 1: 48/48 PASS
seed 2: 48/48 PASS
seed 3: 48/48 PASS
```

A register file relying on its RAM starting at zero to read x0 as zero
passes every riscv-test, and fails every one here.

## Slow memory

The test memories (`rtl/top.sv`) answer in a cycle, unless told to stall:
`make stall-test` runs every test with each memory stalling on a random 30%
of cycles (`STALL_PCT`), under seeds 1-3:

```
seed 1: 48/48 PASS with 30% memory stalls
seed 2: 48/48 PASS with 30% memory stalls
seed 3: 48/48 PASS with 30% memory stalls
```

It also passes at 75%. EX/MEM not holding during a data stall fails 46 or
47 of the 48 tests; decode not getting a bubble during an instruction stall
fails 43 to 46.

## Caches

`make cache-test` checks the caches ([rtl/cache/README.md](../rtl/cache/README.md))
three ways. First the riscv-tests, on the core behind them and an
access-fault test of their own (`tests/pma/`), in sixteen configurations of
both data-cache policies, chosen to reach the corners -
lines evicted all the time, a write buffer of one entry, memory from 1 to 20
cycles, random delays per request, direct-mapped to 4-way, and 2- and
4-way caches of only two sets, where replacement decides almost every miss:

```
I$  4096 B, D$  4096 B write-back, 4/2-way, 16 B lines, 4-entry buffer, latency 10+0 : 92/92 PASS
I$  4096 B, D$  4096 B write-back, 1/1-way, 16 B lines, 4-entry buffer, latency 10+0 : 92/92 PASS
...
I$   128 B, D$    64 B write-through, 2/2-way, 16 B lines, 1-entry buffer, latency  3+20: 92/92 PASS
```

Programs only reach so many of a cache's corners, so then the memory system
alone (`sim/cache/cache_main.cpp`): driven the way the core drives it, but
far harder - fetches that jump and get redirected mid-miss, loads and
stores of every width packed into a small window that wanders, so lines
conflict, get evicted dirty and are read back, or are refilled while writes
to them still wait in the buffer. Every instruction and loaded word is
checked against a model of memory, and a stall that lasts 2000 cycles is a
deadlock. A million cycles in each of sixteen cache configurations and four
memory timings - 64 runs, 16 million accesses, in seconds:

```
I$  4096 B, D$  4096 B write-back   , 4/2-way, 16 B lines, 4-entry buffer, latency  1+0 : PASS: 507926 fetches, 110453 loads, 83362 stores checked
...
I$   128 B, D$   128 B write-through, 4/4-way, 16 B lines, 2-entry buffer, latency 20+5 : PASS: 48026 fetches, 15220 loads, 11333 stores checked
```

A wrong replacement choice can't make a cache return a wrong value - only
miss more - so neither of those would notice one. The third check is the
replacement policy alone (`rtl/cache/cache_lru.sv`, `sim/cache/lru_main.cpp`):
random hits, fills and invalid ways, and every cycle the victim it names
checked against a model of least-recently-used - a million cycles each for
2 and 4 ways, from 2 sets to 64.

Planted bugs, from before the caches had ways - how many of the eight
riscv-tests configurations of the time failed, and how many of the 36
random runs (16 write-back, 20 write-through):

| Bug | riscv-tests | Random traffic |
|---|---|---|
| A store not forwarded to the access right behind it | 8 | 35 |
| Line fills not waiting for buffered writes to their line (write-through) | 3 of 3 | 20 of 20 |
| No pause after an instruction fill (old tag and data read as a hit) | 2 | 36 |
| No pause after a data fill | 8 | 36 |
| Stores never written into the line | 8 | 36 |
| The arbiter sending read data to the wrong cache | 8 | 36 |
| The data cache's lookup not held during a stall | 8 | 36 |
| Store hits not marking the line dirty (write-back) | 0 of 5 | 16 of 16 |
| Dirty lines evicted without being written back | 0 of 5 | 16 of 16 |
| A written-back line's words a beat late | 0 of 5 | 16 of 16 |
| A written-back line sent to the new line's address | 0 of 5 | 16 of 16 |
| A store miss not written after its fill | 5 of 5 | 16 of 16 |
| The store after a fill not forwarded | 5 of 5 | 16 of 16 |

The riscv-tests store and load right away, so they never evict a dirty line
and read it back - four write-back bugs pass them all. The pause after an
instruction fill is similar: without it the cache mostly just refills a
line twice, and returns a wrong instruction only when a redirect lands,
mid-fill, on another address in the same line slot. The testbench's first
version missed the lookup bug: while stalled, it showed the cache the
access just taken, not the one behind it as the frozen pipeline does.

Planted in the set-associative caches - against the fifteen riscv-tests
configurations (seven with more than one way) and the 64 random runs (28
with ways), and the replacement unit test:

| Bug | riscv-tests | Random traffic | Replacement test |
|---|---|---|---|
| Instruction fills always written into way 0 | 7 | 28 | - |
| Instruction hits always read from way 0 | 7 | 28 | - |
| A store hit written into the victim way, not the one it hit | 4 | 28 | - |
| Eviction checking the dirty bit of the way that hit, not the victim's (write-back) | 0 of 4 | 16 of 16 | - |
| A written-back line sent with way 0's tag (write-back) | 0 of 4 | 16 of 16 | - |
| An invalid way not chosen before the least recently used | - | - | fails |
| Ways more recent than the touched one not aged | - | - | fails |

As with the direct-mapped caches, the riscv-tests never evict a dirty line,
so the write-back bugs pass them. One bug passes everything: an instruction
cache that never tells the replacement unit about its hits evicts by fill
order instead - correct, only slower: CoreMark 2.717 instead of 2.721 with
2-way caches. The unit test checks the policy, not each cache's use of it;
that shows only in the performance numbers.

### fence.i

The random traffic also writes code: now and then a store goes to the
instructions just ahead of fetch, and now and then the data side issues a
`fence.i`. Until a `fence.i` completes, a fetch there may return any
value the word has had since the last one; after it, only the newest -
hundreds of them a run, over every set and way. Planted, against the 64
random runs and the riscv-tests' fifteen configurations:

| Bug | Random traffic | riscv-tests (`fence_i`) |
|---|---|---|
| The instruction cache acknowledging, but dropping nothing | 36 | 6 |
| No write-back walk | 20 | 9 |
| The walk stopping a set early | 12 | 1 |
| Dropping lines without waiting for the instruction cache to be idle (mid-fill) | 21 | 0 |
| Write-through: not waiting for the write buffer to drain | 11 | 0 |
| No fetch again after `fence.i` (in the pipeline) | - | 15 of 15 (`fence_i_next`; `fence_i` passes) |

Upstream's test alone would have let two of the cache bugs and the
pipeline one through.

## AXI

The core's two bus masters (`rtl/bus/`, [integration.md](integration.md))
are checked twice over.

In simulation, `sim/axi4_check.sv` and `sim/axil_check.sv` watch both
links in every cached simulation - the riscv-tests, the random traffic,
the benchmarks, FreeRTOS - and stop the run at the first breach: a VALID
dropped, or its payload changed, before READY; W beats against `AWLEN`
and LAST; responses only when owed; one transaction at a time; and OKAY
on every line fill and write-back, since the core doesn't act on errors
there yet. With jitter, the memory model also holds its READYs low and
pauses between read beats, so the masters' waiting is exercised: a memory
that's always ready would hide a master that doesn't wait. Planted in the
AXI4 master, against the random runs and the riscv-tests' configurations:

| Bug | Random traffic (of 64) | riscv-tests (of 15) |
|---|---|---|
| `ARVALID` dropped before `ARREADY` | 32 | 9 |
| A line write's `AWLEN` one short | 32 | 9 |
| `WLAST` a beat early | 32 | 9 |
| No wait for a write's B response | 48 | 14 |

The configurations that pass are the ones without backpressure or without
dirty lines - nothing to wait for, or no line writes.

Formally, `make formal-axi` proves each master against its properties
(`formal/axi/*_props.sv`) with SymbiYosys and ABC's `pdr` - for every
input sequence and any number of cycles, not to a depth - the slave
assumed to keep the protocol. The AXI4 master, at 2-, 4- and 8-word
lines: the VALID rules, the fixed fields, one transaction at a time and
no read before the last write's response, that what it sends is what
the bus handed it - each address, length and word, a line write's words
in order - and that no VALID is up in the cycle a request is taken: every
output comes from a flip-flop (Phase 8). Three bugs planted in that change
each fail the proof: a VALID raised in the request's cycle, a line write's
word sent before it's buffered, and a word write's data taken from the bus
rather than the register. The I/O port: the VALID rules; that each access taken into MEM
becomes exactly one AXI4-Lite access carrying it - a store reaches a
peripheral once, never twice, never unasked; and that MEM is held until
the answer, then given its word and its error. The three master bugs above
and the I/O port's original `DONE` (below) each fail them.

Writing the I/O port's properties found a real gap: after an answer, the
port returned to idle a cycle later whether or not MEM had moved on, and
would have sent the same access again if it hadn't. In this core MEM
always moves on then, so no test could see it; the port now waits for
MEM, and the proof holds whatever the rest of the pipeline does.

Not caught: the data cache ignoring the I/O port's stall (`hold`), and so
taking the access behind an I/O one early. Only an interrupt taken right
after the I/O instruction, whose handler reads that address, could tell.

## Spike

riscv-tests only check the values each test looks at. `make spike-check`
also runs every test in [Spike](https://github.com/riscv-software-src/riscv-isa-sim),
the RISC-V reference simulator, and compares the two retirement traces
instruction by instruction (`scripts/spike_diff.py`; the simulator's trace
is `SIM_TRACE=<path>`, one `<pc> <rd> <value>` line per writeback). A bug
planted in `add` is flagged at the first instruction it affects.

Spike is a submodule (`vendor/spike`), built the first time it's needed;
that needs `device-tree-compiler`, `autoconf` and `automake`. It's not in CI:
building it takes a couple of minutes on every push.

## riscv-arch-test

[riscv-arch-test](https://github.com/riscv-non-isa/riscv-arch-test) tests
write their results to a signature region; `make arch-test-check` dumps it
from the simulator and compares it word for word with Spike's
(`scripts/arch_test_diff.py`), for the base integer and M suites:

```
add-01       MATCH (1362 words)
...
remu-01      MATCH (1764 words)
```

A bug planted in `xor` is flagged at the exact word it corrupts. See
[tests/riscv-arch-test/README.md](../tests/riscv-arch-test/README.md) for
scope and why it's pinned to the older, lighter-weight framework.

## Formal verification

`make formal` uses [riscv-formal](https://github.com/YosysHQ/riscv-formal)
to prove the core correct for *every* program and memory content - about
half an hour on 16 cores (an hour for the run below, beside two ASIC
builds), for two runs of the same 109 checks:

- **`checks`**: single-cycle memories, to 25 cycles from reset, the
  register check to 15 (`formal/checks.cfg`);
- **`stalls`**: either memory may also stall on any cycle, to 12 cycles
  (`formal/stalls.cfg`, see [below](#stalling-memory)).

```
checks/causal_ch0              PASS      34s
...
checks/reg_ch0                 PASS     509s
...
stalls/pc_fwd_ch0              PASS    1668s
stalls/reg_ch0                 PASS     750s
stalls/unique_ch0              PASS      32s
218 passed, 0 failed
```

Built with `RISCV_FORMAL`, the core reports each retiring instruction
through riscv-formal's trace port (RVFI, end of `rtl/datapath.sv`): what it
actually did - operands after forwarding, the next PC as it worked it out.
The checks hold that against the spec:

- **62 instruction checks**, one per RV64IM instruction except `fence`,
  `ecall` and `ebreak` - including that a misaligned load, store or jump
  target traps;
- **`reg`**: every register read returns the last value written - this is
  what checks forwarding, stalls and the register file's bypass;
- **`pc_fwd`, `pc_bwd`**: each instruction starts where the previous one
  said execution goes next - branch prediction and recovery;
- **`unique`, `causal`, `causal_mem`**: instructions retire once, in order,
  and nothing is read before an earlier instruction writes it;
- **`liveness`, `hang`**: no deadlock;
- **`ill`**: the all-zero instruction traps (other reserved encodings:
  `tests/decode/reserved.S`);
- **`csrw`**, one per CSR (17): every CSR instruction on it - read, write,
  set, clear, register or immediate operand - returns the old value and
  writes what the spec says; **`csr_ill`** (10): CSRs the core doesn't have
  trap; and **`csrc_*`**: the constant ones stay constant, `mscratch` holds
  what's written, `mcycle` and `minstret` count up, and reserved bits of
  `mstatus`, `mie` and `mip` read 0.

Both memory buses carry arbitrary values every cycle, the three interrupt
lines rise and fall whenever the solver likes, and unreset state (register
file, branch predictor, pipeline data) starts arbitrary - so a predictor
in any state is proven never to change results, and every check holds with
interrupts landing anywhere. `formal/wrapper.sv` assumes nothing about the
program. (Before traps, it had to assume software never did what the spec
makes trap: misaligned accesses and jump targets.) riscv-formal doesn't
model `ecall`, `ebreak`, `mret` or interrupt entry, beyond the instructions
around them staying consistent; the `rv64mi` and interrupt tests cover
those.

**Multiply and divide** can't be proven in practical time, so formal builds
use riscv-formal's standard `RISCV_FORMAL_ALTOPS`: the units compute
stand-in functions (rs1 +/- rs2, XORed with a constant), which proves
everything around them - operands, stalls, the divider's start, hand-off
and abort, writeback. The divider also counts 3 steps instead of 32 there,
so a divide finishes inside the proofs. The real arithmetic is checked by
[`make mdu-test`](#multiplier-and-divider) and the test suites.

### Stalling memory

In the `stalls` run, `formal/wrapper.sv` lets each memory stall on any
cycle, but one cycle at a time: either port, both at once, against any
instruction mix - a divide, a multiply, a redirect. Longer stalls aren't
proven, only simulated (`make stall-test`): a long data stall freezes the
pipeline, so mostly holds the same state longer, and a long instruction
stall drains bubbles into the pipeline as a redirect does, but neither is
exactly what the proofs cover. The `liveness` and `hang`
checks see a fairer memory still, never stalling two cycles running: their
bounded depth has to fit whole instructions through, and a memory that
keeps stalling can slow the pipeline until nothing retires in time - which
is slowness, not a deadlock.

It's shallower because stalls multiply the timings to rule out: at depth 25
the `reg` and `pc_fwd` checks hadn't finished after an hour, and at 15
`pc_fwd` still took over 7 minutes. Depth 12 leaves room for several
instructions to retire around the stalls. Planted bugs, all caught:

| Bug | Caught by |
|---|---|
| EX/MEM not holding during a data stall | 45 instruction checks, `reg`, `pc_fwd`, `hang` |
| MEM/WB not holding during a data stall | 45 instruction checks, `reg` |
| No bubble into decode during an instruction stall | `pc_fwd` |
| Multiplier not holding during a data stall | the 4 multiply checks |

**It found a real bug:** `jalr` didn't clear bit 0 of its target. The right
instruction was still fetched (memory ignores the low address bits), but
the PC kept the odd value, so every later PC+4, branch target and return
address was off by one. No test hit it.

**Planted bugs**, each caught by the check you'd expect:

| Bug | Caught by |
|---|---|
| WB-to-EX forwarding for rs1 removed | `reg` |
| `jal` result stall reverted | `reg` |
| Register-file write bypass removed | `reg` |
| Mispredicts always recovering to the target | `pc_fwd` |
| A deadlocking stall | `hang`, `liveness` |
| `add` wrong for one operand combination | `insn_add`, `insn_addi` |
| Divider releasing a cycle early | the 4 divide checks |
| No bubbles into MEM during a divide | divide checks, `pc_fwd`, `reg` |
| A wrong-path divide still starting | `pc_fwd` |
| Multiply/divide result stall removed | all 8 M checks |
| Multiplier result a cycle late | the 4 multiply checks |

It's bounded model checking: proven to 25 cycles (12 with stalls), not forever. About 20
instructions can retire ahead of the one checked, against the 4 the
pipeline can make interact. The cost roughly triples every 5 cycles of
depth, mostly the `reg` check.

Tooling: riscv-formal and [SymbiYosys](https://github.com/YosysHQ/sby) are
submodules (`git submodule update --init vendor/riscv-formal vendor/sby`);
sby is pinned to the release matching Ubuntu 24.04's Yosys 0.33 and needs
`python3-click`. The engine is ABC's `bmc3`, part of Yosys (Ubuntu's
Boolector is too old, Z3 far too slow). `make -C formal trace C=<run>/<check>`
turns a counterexample into a waveform.

## Multiplier and divider

`make mdu-test` (`sim/mdu/`) drives the multiplier and divider directly and
compares every result with a C++ model of the ISA: every pairing of 19 edge
values (0, +-1, `0x80000000`, `0x7fffffff`, ...) for every operation, then
200,000 random operand pairs (`RANDOM=`, `SEED=`), and each divide's
34-cycle latency. A remainder with the divisor's sign, or `mulh` testing the
wrong sign bit, fails it with the operands named.

## FreeRTOS

`make rtos-test` runs FreeRTOS V11.3.3 on the simulated SoC (rtos/), with
single-cycle memory and through the caches. The kernel and its generic
RISC-V port are unmodified (vendor/freertos); ours are the configuration,
the startup code, a console and a minimal C library (rtos/libc/: the four
string functions the kernel and GCC call - the toolchain has none).

The demo checks itself and prints a line per test, then PASS or FAIL;
bench/sim_main.cpp stops on that line:

| Test | What it exercises |
|---|---|
| queue | a producer and a consumer through a 4-deep queue, both blocking: 32 items, in order |
| timer | an auto-reload software timer giving a semaphore every 10 ticks: period exact to the tick |
| mutex | two priorities taking turns on a shared counter, holding the mutex across a delay (priority inheritance): no lost updates |
| tick | `xTaskDelayUntil` for 50 ticks, against `mtime`'s clock cycles |
| slicing | two equal-priority tasks that never block both progressing: preemption by the tick |

All output goes through an interrupt-driven UART driver (the UART-ready
interrupt, `FromISR` calls), so the external interrupt runs throughout,
and a failed assertion, an unexpected trap, a stack overflow or running
out of heap print FAIL too. Each run takes about 1.7 M cycles (80 ticks of
1 ms at the simulated 16.875 MHz), a few seconds.

Planted bugs (each FAIL in the first configuration run):

| Bug | Result |
|---|---|
| An exception's `mepc` = the next instruction (the kernel adds 4 itself) | FAIL: exception, a load from a stack-fill address |
| An interrupt's `mepc` = the instruction just committed, so it runs twice | FAIL: exception, the same |
| Writes to `mtimecmp`'s high word ignored: no tick | FAIL: no PASS within 2 s |
| Interrupts taken with `mstatus.MIE` clear, inside critical sections | FAIL: no PASS within 2 s |
| `memcpy` copying one byte less | FAIL: no PASS within 2 s (the console's 1-byte items are lost) |
| The UART interrupt never disabled once the queue is empty | FAIL: no PASS within 2 s (an interrupt storm) |
| The mutex test without its mutex | FAIL: mutex, count 16 instead of 20 |

## The chip

`make chip-rtl-test` runs the test programs and the FreeRTOS demo on the
chip as it goes to SKY130 (`soc/chip.sv`: the core with 1 KB caches, the
peripherals), with main memory outside it on the AXI4 pins
(`sim/chip_top.sv`, the protocol checker watching them). The testbench sees
the pins only. The demo's verdict is on the UART; a test program's is the
word its environment stores, which the `fence.i` that follows writes back
from the data cache, so it shows on the bus. Flip-flops start at random:
the chip has to come up from its reset pin. The demo is built for the
chip's clock, with an 8 kHz tick that keeps its cycles per tick, and so its
length, as on the SoC.

`make chip-test` runs the same on the routed netlist, then compares every
program's and the demo's cycle count with the RTL's: 71 of 71 must be
equal. For that both start zeroed: the branch predictor's table isn't
reset, and its starting contents change cycle counts, never results.

Planted bugs in the chip top, each caught:

| Bug | Caught by |
|---|---|
| The timer and software interrupt wires swapped | 4 interrupt tests, and the demo |
| The reset synchronizer never asserting reset | every program times out |
| The reset synchronizer never releasing it | every program times out |
| The core's `mtime` unconnected | lint, before any test |

## RAM macros

With `RAMS=1` the chip's cache arrays are RAM macros from OpenROAD's
`generate_ram` ([asic.md](asic.md#ram-caches)); in every other build they
are `rtl/cache/cache_ram.sv`'s model. Three things tie the two together:

- `make -C sim/ram` runs each macro's gate netlist, with functional models
  of its cells (`sim/ram/cells.v`), beside the model for 200,000 random
  cycles of reads and masked writes, comparing every read.
- `make -C sim/cache RAMS="<netlists>"` runs the random memory-system test
  with the macros' netlists in place of the model.
- The chip with the macros passes DRC, LVS and the gate-level tests, with
  the macros' netlists inside (`sim/ram/ram_models.sv` wraps them for the
  testbench).

Planted, each caught:

| Bug | Caught by |
|---|---|
| The model returns the old word on a read of a word being written | `sim/ram` |
| A store's byte mask loses a bit | the random memory-system test |
| The data cache's tag read address not held during a miss | the random memory-system test (at cycle 1,184) |
| An instruction fill writes every way | the random memory-system test |
| Two data nets swapped in a macro's netlist (CDL) | the macro's LVS |
| Two read nets swapped on one macro in the chip's netlist | the chip's LVS |

## Phase 7's logic

The return-address stack is covered by riscv-formal like any predictor -
what it predicts must never change results - and by
`tests/predict/returns.S`: returns the stack gets wrong (nested deeper than
it, a changed or offset return address, `x5`, coroutines swapping with one
`jalr`, calls on a mispredicted path), each matched against Spike. The
instruction cache's early restart and the (off) prefetcher are covered by
the cache tests, the AXI checkers and the random memory-system test, which
now also rewrites the line being prefetched, runs `fence.i`, then fetches
it. Reads are wrapping bursts; `make formal-axi` proves the master's.

Planted bugs, each from a clean build:

| Bug | Caught by |
|---|---|
| EX taking any predicted return target as right | `returns` |
| The stack pointer not restored after a redirect | nothing, as it must: 3 more cycles in 59,000, results unchanged |
| A word served from the array in the cycle it's written | the random test |
| The word just arrived also read from the array | the random test |
| The victim's old line left valid during the fill | the random test |
| The memory asked for the line, not the missed word | the random test |
| Prefetch buffer kept across `fence.i` | the random test's rewrite of the prefetched line (it passed before that was added) |
| Prefetch buffer words taken before they arrive | the random test |

## 64 bits

The core became RV64 in Phase 6, first beside RV32 (dropped in Phase 8,
at the `rv32-final` tag). What was added for it was checked as below; the
checks above all run at 64 bits. The bus masters' proofs (`make
formal-axi`) became 64-bit when RV32 went; a write strobe bit dropped in
the I/O port and `WLAST` a beat early in the AXI4 master each fail them.

**Formal at 64 bits** differs from the 32-bit runs in two ways. The register
check goes to 15 cycles rather than 25: it takes 6 minutes there, and gave
no answer in over an hour at 25 (`formal/checks.cfg`). And riscv-formal's
`csrc_any` check holds the value written in 32 bits, so it fails on any
wider CSR: the build uses a copy with that one line widened
(`formal/Makefile`).

**It found nothing in the core** that the tests hadn't. Its stand-in for
the multiplier was mine to get wrong: it read the operands in the second EX
cycle, where they're gone - caught by the five multiply checks.

**A gap it showed:** riscv-formal's `ill` check tries only the all-zero
word, so nothing checked that reserved encodings trap - a decoder accepting
a 6-bit `slliw` shift passed everything. `tests/decode/reserved.S` does now,
with Spike agreeing.

**Planted bugs** in the new logic, each from a clean build:

| Bug | Caught by |
|---|---|
| A W result not sign-extended; a W shift taking 6 bits of amount | `add`, `sllw` |
| A partial product left out; the sign correction off by one | `mdu-test` |
| The correction taken from the second cycle's operands | `mulh` |
| `divw`'s operands zero-extended | `mdu-test` |
| `sw` ignoring which half of the doubleword; its value not copied there | `ld_st` |
| `lwu` sign-extending | `lwu` |
| `misa` saying RV32 | `mcsr` |
| The instruction cache picking the wrong half | every test |
| A peripheral write reaching both registers of a pair | `irq_stress` |
| `slliw` accepting 6 bits; `mcycleh` existing | `reserved` |

One more was harmless: the multiplier capturing its partial products again
in the second cycle, which the reduction samples at the same edge.

## Gate-level netlists

`make synth-test` synthesizes the core (`riscv`, no memories) with Yosys,
technology-independent (`synth/`; gate counts in `synth/build/generic.stat`),
and runs all the tests on the gate-level netlist (built with `-fno-gate`: CI's
Verilator 5.020 miscompiles the multiplier's netlist without it), behind
`sim/netlist_wrapper.sv`. Cycle counts must match the RTL's exactly. The
synthesis fails on combinational loops, multiple or missing drivers, or a
latch. Breaking one XOR gate in the netlist by hand fails every test. It
takes about five minutes, against the ASIC flow's routed-netlist run
(`make asic-test`), which needs Docker and a full ORFS run.
