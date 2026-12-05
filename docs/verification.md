# Verification

Five independent checks, all open source, all but Spike in CI:

| | What it checks | Command |
|---|---|---|
| [riscv-tests](#riscv-tests) | 48 self-checking test programs (40 base integer, 8 M) | `make test` |
| [Randomized initial state](#randomized-initial-state) | the same, with every unreset flop and RAM word random | `make rand-test` |
| [Spike](#spike) | the full retirement trace against the reference simulator | `make spike-check` |
| [riscv-arch-test](#riscv-arch-test) | 39 signature tests (base integer + M) against Spike | `make arch-test-check` |
| [riscv-formal](#formal-verification) | every instruction against the ISA spec, for every program, to 25 cycles | `make formal` |
| [Multiplier/divider](#multiplier-and-divider) | the M arithmetic against a C++ model | `make mdu-test` |

Plus gate-level simulation of synthesized netlists - see
[fpga.md](fpga.md#synthesis) (`make synth-test`, `make board-netlist-sim`)
and [asic.md](asic.md#checks) (`make asic-test`).

Every check was also shown to fail on a bug planted on purpose - otherwise
a passing check could be checking nothing.

## riscv-tests

`make test` builds the Verilator simulator, assembles every vendored
`rv32ui` and `rv32um` test, and runs them:

```
add          PASS (501 cycles)
...
remu         PASS (367 cycles)
```

`tests/riscv-tests/isa/` holds unmodified upstream files - see
[tests/riscv-tests/README.md](../tests/riscv-tests/README.md) for what's
vendored, what's left out and why. Only the environment is this project's:
upstream's `env/p/riscv_test.h` reports through `ecall` and a trap handler,
which this core doesn't have, so `tests/env/riscv_test.h` keeps the same
macro API but signals completion by storing to `SIGNATURE_ADDR`
(`0x80002ffc`): `1` for pass, `(testnum << 1) | 1` for the failing check.
`sim/sim_main.cpp` watches for that store and reports PASS, FAIL or
TIMEOUT. Tests link at `0x80000000`, the core's reset vector.

The test list comes from the directories, so vendoring a test adds it. To
debug one, dump a waveform:

```
SIM_VCD=/tmp/add.vcd sim/obj_dir/Vtop +TESTNAME=add \
    +IMEM=tests/build/add.imem.hex +DMEM=tests/build/add.dmem.hex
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
add-01       MATCH (590 words)
...
remu-01      MATCH (754 words)
```

A bug planted in `xor` is flagged at the exact word it corrupts. See
[tests/riscv-arch-test/README.md](../tests/riscv-arch-test/README.md) for
scope and why it's pinned to the older, lighter-weight framework.

## Formal verification

`make formal` uses [riscv-formal](https://github.com/YosysHQ/riscv-formal)
to prove the core correct for *every* program and memory content, up to 25
cycles from reset - about 2 minutes on 16 cores:

```
causal_ch0               PASS       9s
...
reg_ch0                  PASS     131s
unique_ch0               PASS      10s
53 passed, 0 failed
```

Built with `RISCV_FORMAL`, the core reports each retiring instruction
through riscv-formal's trace port (RVFI, end of `rtl/datapath.sv`): what it
actually did - operands after forwarding, the next PC as it worked it out.
The checks hold that against the spec:

- **45 instruction checks**, one per RV32IM instruction except `fence`,
  `ecall` and `ebreak`;
- **`reg`**: every register read returns the last value written - this is
  what checks forwarding, stalls and the register file's bypass;
- **`pc_fwd`, `pc_bwd`**: each instruction starts where the previous one
  said execution goes next - branch prediction and recovery;
- **`unique`, `causal`, `causal_mem`**: instructions retire once, in order,
  and nothing is read before an earlier instruction writes it;
- **`liveness`, `hang`**: no deadlock.

Both memory buses carry arbitrary values every cycle, and unreset state
(register file, branch predictor, pipeline data) starts arbitrary - so a
predictor in any state is proven never to change results. `formal/wrapper.sv`
assumes only that software never does what the spec makes trap and this
core doesn't support: misaligned loads/stores and jump targets.

**Multiply and divide** can't be proven in practical time, so formal builds
use riscv-formal's standard `RISCV_FORMAL_ALTOPS`: the units compute
stand-in functions (rs1 +/- rs2, XORed with a constant), which proves
everything around them - operands, stalls, the divider's start, hand-off
and abort, writeback. The divider also counts 3 steps instead of 32 there,
so a divide finishes inside the proofs. The real arithmetic is checked by
[`make mdu-test`](#multiplier-and-divider) and the test suites.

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

It's bounded model checking: proven to 25 cycles, not forever. About 20
instructions can retire ahead of the one checked, against the 4 the
pipeline can make interact. The cost roughly triples every 5 cycles of
depth, mostly the `reg` check.

Tooling: riscv-formal and [SymbiYosys](https://github.com/YosysHQ/sby) are
submodules (`git submodule update --init vendor/riscv-formal vendor/sby`);
sby is pinned to the release matching Ubuntu 24.04's Yosys 0.33 and needs
`python3-click`. The engine is ABC's `bmc3`, part of Yosys (Ubuntu's
Boolector is too old, Z3 far too slow). `make -C formal trace C=<check>`
turns a counterexample into a waveform.

## Multiplier and divider

`make mdu-test` (`sim/mdu/`) drives the multiplier and divider directly and
compares every result with a C++ model of the ISA: every pairing of 19 edge
values (0, +-1, `0x80000000`, `0x7fffffff`, ...) for every operation, then
200,000 random operand pairs (`RANDOM=`, `SEED=`), and each divide's
34-cycle latency. A remainder with the divisor's sign, or `mulh` testing the
wrong sign bit, fails it with the operands named.
