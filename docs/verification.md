# Verification

Independent checks, all open source; in CI all but Spike, riscv-arch-test
and the RAM macros' and routed chip's checks (they need Spike or the ASIC
flow):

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

Plus gate-level simulation: [Gate-level netlists](#gate-level-netlists)
(`make synth-test`) and [asic.md](asic.md#checks) (`make asic-test`).

Every check was shown to fail on a bug planted on purpose, so a pass means
something. The counts below are from when each check was added, often on
the 32-bit core with fewer tests.

## riscv-tests

`make test` runs the vendored `rv64ui`, `rv64um` and `rv64mi` tests
(unmodified, see [tests/riscv-tests/README.md](../tests/riscv-tests/README.md))
and ours. A test stores its result to `SIGNATURE_ADDR` (`0x80002ffc`),
which `sim/sim_main.cpp` watches. The test environments are ours; `rv64mi`
leaves out `breakpoint` and `pmpaddr`, for extensions the core doesn't
have. `fence_i` is built from a copy with two labels named, to dodge an
assembler bug; it never overwrites fetched code, so ours,
`tests/fencei/fence_i_next.S`, does.

### Interrupts

`tests/irq/` are ours: each interrupt held off while disabled and taken
when enabled, with the right `mcause`, `mstatus` and `mepc`; vectored
`mtvec`; and `irq_stress`, a workload interrupted every 100-163 cycles that
must end with the same registers and memory as without.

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
| Unimplemented CSRs not trapping | formal's `csr_ill` checks (and `csr_illegal` now) |

**Illegal CSR accesses** are found in ID (`rtl/common/csr_check.sv`);
`tests/decode/csr_illegal.S` tries 21 accesses, Spike agreeing, and the
check matches the logic it replaced on all 32,768 inputs:

| Bug | Caught by |
|---|---|
| Writes to read-only CSRs allowed: all, `csrrw` from `x0`, or set and clear | `csr_illegal` only |
| A counter, its event or `mconfigptr` missing, or an address next to one accepted (6 bugs) | `csr_illegal` only |
| The illegal access not raised, raised with the wrong cause, or every address accepted | `csr_illegal`, `reserved` |
| Read-only told by one address bit instead of two | `csr_illegal`, `instret_overflow` |
| `mip`, `minstret` or `mtval` missing | `irq_timer`; `instret_overflow`; 4 tests |
| Reads of read-only CSRs trapping; the wrong instruction bits | 23 tests |
| Any instruction checked as if it were a CSR one | every test |
| A trapping instruction still writing its CSR | nothing (harmless: no such trap writes a CSR) |

`io_fault`: loads and stores outside the peripherals' map trap as access
faults; the I/O port ignoring an error answer fails it everywhere.

## Randomized initial state

`make rand-test` starts every unreset flop and RAM word random
(`--x-initial unique`) and runs every test under three seeds. A register
file relying on zeroed RAM for x0 passes every riscv-test and fails every
one here.

## Slow memory

`make stall-test` runs every test with each memory stalling on a random
30% of cycles (it also passes at 75%). EX/MEM not holding in a data stall
fails nearly every test; decode not getting a bubble in an instruction
stall nearly as many.

## Caches

`make cache-test` checks the caches
([rtl/cache/README.md](../rtl/cache/README.md)) three ways:

- the riscv-tests through them in sixteen configurations - tiny caches, a
  one-entry write buffer, 1- to 20-cycle memory, random delays,
  direct-mapped to 4-way, caches of two sets;
- the memory system alone under random traffic far harder than a program's
  (`sim/cache/cache_main.cpp`), every word checked against a model - 64
  runs, 16 million accesses;
- the replacement policy against a least-recently-used model
  (`sim/cache/lru_main.cpp`).

Planted before the caches had ways (of 8 riscv-tests configurations and 36
random runs):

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

The riscv-tests never evict a dirty line and read it back, so the random
traffic is what catches write-back bugs. In the set-associative caches (of
15 configurations and 64 runs):

| Bug | riscv-tests | Random traffic | Replacement test |
|---|---|---|---|
| Instruction fills always written into way 0 | 7 | 28 | - |
| Instruction hits always read from way 0 | 7 | 28 | - |
| A store hit written into the victim way, not the one it hit | 4 | 28 | - |
| Eviction checking the dirty bit of the way that hit, not the victim's (write-back) | 0 of 4 | 16 of 16 | - |
| A written-back line sent with way 0's tag (write-back) | 0 of 4 | 16 of 16 | - |
| An invalid way not chosen before the least recently used | - | - | fails |
| Ways more recent than the touched one not aged | - | - | fails |

### fence.i

The random traffic also rewrites code just ahead of fetch and issues
`fence.i`, after which a fetch must see the newest word:

| Bug | Random traffic | riscv-tests (`fence_i`) |
|---|---|---|
| The instruction cache acknowledging, but dropping nothing | 36 | 6 |
| No write-back walk | 20 | 9 |
| The walk stopping a set early | 12 | 1 |
| Dropping lines without waiting for the instruction cache to be idle (mid-fill) | 21 | 0 |
| Write-through: not waiting for the write buffer to drain | 11 | 0 |
| No fetch again after `fence.i` (in the pipeline) | - | 15 of 15 (`fence_i_next`; `fence_i` passes) |

## AXI

The two bus masters ([integration.md](integration.md)) are checked twice.
In simulation, `sim/axi/axi4_check.sv` and `sim/axi/axil_check.sv` watch both
links in every cached run and stop at the first breach of the VALID/READY
rules, burst lengths, LAST, responses or one transaction at a time; the
memory model's jitter makes the masters wait.

| Bug | Random traffic (of 64) | riscv-tests (of 15) |
|---|---|---|
| `ARVALID` dropped before `ARREADY` | 32 | 9 |
| A line write's `AWLEN` one short | 32 | 9 |
| `WLAST` a beat early | 32 | 9 |
| No wait for a write's B response | 48 | 14 |

Formally, `make formal-axi` proves both with SymbiYosys (ABC `pdr`) for
any input sequence and any number of cycles: the protocol rules, that each
master sends exactly what it was handed, that every output comes from a
flip-flop, and that each I/O access becomes exactly one AXI4-Lite access.
The bugs above, three more in the output registers, and the I/O port's
original state machine (which could send an access twice) each fail.

## Spike

`make spike-check` runs every test in
[Spike](https://github.com/riscv-software-src/riscv-isa-sim) too and
compares the retirement traces instruction by instruction
(`scripts/spike_diff.py`); a bug planted in `add` is flagged at the first
instruction it affects. Spike (`vendor/spike`) is built on first use,
needing `device-tree-compiler`, `autoconf` and `automake`.

## riscv-arch-test

`make arch-test-check` compares each
[riscv-arch-test](https://github.com/riscv-non-isa/riscv-arch-test)
signature with Spike's, word for word (`scripts/arch_test_diff.py`); a bug
planted in `xor` is flagged at the word it corrupts. See
[tests/riscv-arch-test/README.md](../tests/riscv-arch-test/README.md).

## Formal verification

`make formal` (about half an hour on 16 cores) runs
[riscv-formal](https://github.com/YosysHQ/riscv-formal)'s 109 checks
twice: with single-cycle memory to 25 cycles (the register check to 15),
and with [stalling memory](#stalling-memory) to 12 - 218 in all, every
program and memory content, interrupts anywhere, unreset state arbitrary.
The core reports each retiring instruction through RVFI (end of
`rtl/core/datapath.sv`); the checks cover every RV64IM instruction, register
reads, the PC sequence (branch prediction and recovery), ordering,
liveness, and every CSR. Multiply and divide use riscv-formal's stand-ins
(`RISCV_FORMAL_ALTOPS`, the divider 3 steps instead of 64); `make
mdu-test` checks the real arithmetic.

It found a real bug: `jalr` didn't clear bit 0 of its target, so every
later PC was off by one. Planted bugs, each caught by the expected check:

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

### Stalling memory

Each memory may stall on any cycle, one at a time; longer stalls are only
simulated (`make stall-test`). Deeper than 12 cycles took too long.

| Bug | Caught by |
|---|---|
| EX/MEM not holding during a data stall | 45 instruction checks, `reg`, `pc_fwd`, `hang` |
| MEM/WB not holding during a data stall | 45 instruction checks, `reg` |
| No bubble into decode during an instruction stall | `pc_fwd` |
| Multiplier not holding during a data stall | the 4 multiply checks |

Tooling: riscv-formal and [SymbiYosys](https://github.com/YosysHQ/sby) are
submodules, sby pinned to match Ubuntu 24.04's Yosys 0.33 (needs
`python3-click`); the engine is ABC's `bmc3`. `make -C formal trace
C=<run>/<check>` turns a counterexample into a waveform.

## Multiplier and divider

`make mdu-test` (`sim/mdu/`) checks every result against a C++ model:
every pairing of 19 edge values for every operation, 200,000 random pairs,
and each operation's latency (2 cycles for a multiply, 66 for a divide, 34
for the W forms).

## FreeRTOS

`make rtos-test` runs FreeRTOS V11.3.3 (`vendor/freertos`, unmodified) on
the SoC, with single-cycle memory and through the caches. The demo
(`rtos/`) checks queues, a software timer, a mutex with priority
inheritance, `xTaskDelayUntil` and time slicing, all output through an
interrupt-driven UART; any assertion, trap, stack overflow or heap
exhaustion prints FAIL.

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

`make chip-rtl-test` runs the tests and FreeRTOS on `soc/chip.sv`, main
memory outside on its AXI4 pins (`sim/chip_top.sv`), seeing only the pins;
flip-flops start random, so the chip must come up from its reset pin.
`make chip-test` does the same on the routed netlist, and all 93 runs must
take the RTL's cycle counts.

| Bug | Caught by |
|---|---|
| The timer and software interrupt wires swapped | 4 interrupt tests, and the demo |
| The reset synchronizer never asserting reset | every program times out |
| The reset synchronizer never releasing it | every program times out |
| The core's `mtime` unconnected | lint, before any test |

## RAM macros

The chip's cache arrays are RAM macros ([asic.md](asic.md#the-chip)),
everywhere else `rtl/cache/cache_ram.sv`'s model. `make -C sim/ram` runs
each macro's netlist beside the model for 200,000 random cycles; `make -C
sim/cache RAMS="<netlists>"` runs the random cache test on the netlists;
and the chip passes DRC, LVS and gate-level tests with them inside.

| Bug | Caught by |
|---|---|
| The model returns the old word on a read of a word being written | `sim/ram` |
| A store's byte mask loses a bit | the random memory-system test |
| The data cache's tag read address not held during a miss | the random memory-system test |
| An instruction fill writes every way | the random memory-system test |
| Two data nets swapped in a macro's netlist (CDL) | the macro's LVS |
| Two read nets swapped on one macro in the chip's netlist | the chip's LVS |

## Return-address stack and early restart

`tests/predict/returns.S` exercises the returns the stack gets wrong,
matched against Spike; riscv-formal proves the stack never changes
results. Early restart and the (off) prefetcher are covered by the cache
tests and the AXI checkers.

| Bug | Caught by |
|---|---|
| EX taking any predicted return target as right | `returns` |
| The stack pointer not restored after a redirect | nothing, as it must: 3 more cycles in 59,000, results unchanged |
| A word served from the array in the cycle it's written | the random test |
| The word just arrived also read from the array | the random test |
| The victim's old line left valid during the fill | the random test |
| The memory asked for the line, not the missed word | the random test |
| Prefetch buffer kept across `fence.i` | the random test's rewrite of the prefetched line |
| Prefetch buffer words taken before they arrive | the random test |

## 64 bits

Everything above runs at 64 bits; the register check is proven to 15
cycles there, and riscv-formal's `csrc_any` check is widened in a copy
(`formal/Makefile`). Formal showed a gap: its `ill` check tries only the
all-zero word, so `tests/decode/reserved.S` now checks that reserved
encodings trap.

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

## Gate-level netlists

`make synth-test` (~5 min) synthesizes the core with Yosys
(`synth/`, gate counts in `synth/build/generic.stat`) and runs all tests on
the netlist, with the RTL's cycle counts exactly. Synthesis fails on
combinational loops, multiple or missing drivers, or a latch; breaking one
XOR gate in the netlist fails every test.
