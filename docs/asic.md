# ASIC: SkyWater SKY130

Two flows: `make asic` takes the pipeline alone from RTL to GDSII, the fast
loop for the core's logic; `make chip` takes [the chip](#the-chip) - the
core with its caches and the peripherals.

`make asic` takes the pipeline (`rtl/riscv.sv`: the core without its caches)
from RTL to GDSII in [SkyWater SKY130](https://github.com/google/skywater-pdk),
an open 130 nm process, with
[OpenROAD-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts)
(ORFS): Yosys synthesis onto the `sky130hd` standard cells, OpenROAD's
floorplan, placement, clock tree, routing and timing repair, and KLayout
for the GDS and the sign-off checks. ORFS runs in Docker (its image pinned
by digest, plus KLayout - `asic/Dockerfile`), so Docker is all you need.

```
make asic                 # RTL -> GDSII, then this summary (~10 min)
make -C asic drc lvs      # sign-off checks (~4 min and ~1 min)
make asic-test            # riscv-tests on the routed netlist
```

It's the pipeline alone, as a hard macro: memory buses are pins, the register
file and branch predictor are flip-flops.

```
================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                    =
=                                                              =
=  Clock target:   7.4 ns (135.1 MHz)                          =
=  Timing:         setup slack +0.04 ns, hold slack +0.38 ns   =
=  Fmax:           135.9 MHz                                   =
=  Cells:          21936 standard cells, 2478 flip-flops       =
=  Cell area:      194,425 um^2 in 414,282 um^2 of core (47%)  =
=  Power:          39.0 mW (default activity)                  =
=  DRC:            clean                                       =
=  LVS:            netlists match                              =
================================================================
```

With Phase 7's return-address stack the pipeline is 22,394 cells and
202,213 µm², and meets 7.4 ns with +0.27 ns (Fmax 140 MHz); DRC and LVS
weren't rerun on that layout.

The die is 0.65 x 0.65 mm. About 80% of the power is flip-flops and their
clock tree - half the flip-flops are the register file (992) and the
predictor's table (256), which a real chip would put in SRAM.

![The routed core](../asic/layout.webp)

## Speed

ORFS works only as hard as the clock it's asked for (`CLOCK_PERIOD=<ns>`).
Each point a full run:

| Core | Clock asked for | Setup slack | Reached |
|---|---|---|---|
| RV32I | 7.5 ns | -0.05 ns | 132 MHz |
| RV32I | 7.5 ns, 0.15 ns repair margin | +0.10 ns | met (135 MHz) |
| RV32I | 7 ns / 6 ns | -0.11 / -0.93 ns | 141 / 144 MHz |
| RV32IM | 7.5 ns, 0.15 / 0.3 ns margin | -0.24 / -0.25 ns | 129 MHz |
| RV32IM | 7.5 ns, denser placement + 0.3 ns margin | -0.15 ns | 131 MHz |
| RV32IM | 7.8 ns, 0.15 ns margin | +0.05 ns | met (129 MHz) |
| + memory stalls | 7.8 ns, 0.15 ns margin | -0.06 ns | 127 MHz |
| + memory stalls | 7.8 ns, 0.25 ns margin | +0.17 ns | met (131 MHz) |
| + traps | 7.8 / 8.0 / 8.2 ns, 0.25 ns margin | -0.37 / -0.14 / -0.12 ns | 122 / 123 / 120 MHz |
| + traps | 7.8 / 8.0 ns, denser placement (50%) | -0.45 / -0.16 ns | 121 / 123 MHz |
| + traps | 8.0 ns, 0.5 ns margin | -0.26 ns | 121 MHz |
| + traps | 8.2 ns, 0.5 ns margin | +0.11 ns | met (124 MHz) |
| + forwarding from registers, address adder | 7.8 ns | +0.40 ns | met (135 MHz) |
| + flip-flop register file, 128-counter predictor, parallel target adders | 7.8 / 7.5 / 7.4 ns | +0.45 / +0.16 / +0.15 ns | met (136 / 136 / 138 MHz) |
| same | 7.3 ns | +0.09 ns | met (139 MHz) |
| same | 7.2 ns | -0.01 ns | 139 MHz |
| + `fence.i`, access faults | 7.3 ns, 0.5 / 0.4 / 0.6 ns margin | -0.02 / -0.03 / -0.05 ns | 137 / 136 / 136 MHz |
| same | **7.4 ns** | **+0.04 ns** | **met (136 MHz)** |

Timing repair aims 0.5 ns past zero (`SETUP_SLACK_MARGIN`,
`asic/config.mk`), since detailed routing takes back some - about 0.4 ns
now. The M extension made the core 50% bigger (14,387 to 21,819 cells),
the wires longer, and the clock 4% slower. The CSRs and trap logic added
another fifth (to about 24,000 cells, 2,895 flip-flops), and cost 6%.

Until then the critical path ran from WB's result mux, through forwarding
and the ALU's operand muxes and adder, to the data-memory address pin -
which must leave a fifth of the cycle for the SRAM (`asic/constraint.sdc`).
Taking WB's mux off it (forwarding one-hot, straight from MEM/WB) and
giving the address its own adder won back 0.4 ns; reworking what was
built for FPGA block RAM - the register file reading a cycle early, a
256-counter predictor - and adding fetch's two possible targets in
parallel made the core 9% smaller and closed 7.3 ns. `fence.i` and the
access-fault trap added 2% to the cells and nothing to the worst path's
logic, but routing came out 0.11 ns worse: 7.3 ns missed by 20 ps at every
repair margin tried, and the clock went to 7.4 ns. Now no one path
stands out: within 0.3 ns of the worst are the forwarded operands into the
multiplier's partial products, the data address, the next fetch address
(instruction in, address out, in one cycle) and the branch target.

## Checks

Each also shown to fail on a planted fault:

- **DRC** (KLayout, ORFS's sky130hd deck: metal, via and grid rules; the
  standard cells come pre-verified): clean. A met1 spacing violation added
  to the GDS is caught.
- **LVS** (KLayout): the layout matches the netlist. Cross-wiring two gates
  makes it fail. The deck is ORFS's with one step replaced (`asic/lvs.py`):
  its netlist clean-up removes the filler and tap cells one at a time, in
  quadratic time - 10 of its 11 minutes here, and many hours for the chip's
  296,000. Flattening those empty cells removes the same ones at once.
- **Equivalence** (ORFS): the netlist after resizing and after routing is
  identical to the synthesized one. No antenna violations.
- **Gate-level simulation** (`make asic-test`): the routed netlist, with
  models Yosys builds from the cells' Liberty file, runs all the tests
  with the RTL's cycle counts. A flipped XOR in the PC+4 adder fails 3
  tests; one in the branch predictor fails none and only changes cycle
  counts, as formal verification says it must.

## RV64

The same pipeline at `XLEN = 64` (`make asic XLEN=64`, `make asic-test
XLEN=64`; `make -C asic XLEN=64 drc lvs`), at 9 ns:

```
================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                    =
=                                                              =
=  Clock target:   9 ns (111.1 MHz)                            =
=  Timing:         setup slack +0.11 ns, hold slack +0.38 ns   =
=  Fmax:           112.4 MHz                                   =
=  Cells:          49842 standard cells, 4927 flip-flops       =
=  Cell area:      442,885 um^2 in 971,997 um^2 of core (46%)  =
=  Power:          71.6 mW (default activity)                  =
=  DRC:            clean                                       =
=  LVS:            netlists match                              =
================================================================
```

2.3 times the cells and cell area of RV32, on a die of about 1 x 1 mm, at
111 MHz against 135. Its worst path runs from the CSR number in MEM through
the trap decision to the next fetch address. Routed netlist: the 89 RV64
tests pass. This was one run at the first period tried, with 0.11 ns to
spare; the clock wasn't pushed. The chip stays RV32.

## The chip

`soc/chip.sv`: the core with its L1 caches, the peripherals (UART, LEDs,
timer, software interrupt), and a reset synchronizer. Main memory is off the
chip. Its pins are the clock, an asynchronous active-low reset, the AXI4
master, the UART's output and 8 LEDs.

```
make chip                 # RTL -> GDSII (~80 min)
make chip-signoff         # DRC and LVS (~40 min)
make chip-test            # the tests and FreeRTOS on the routed netlist (~7 min)
```

```
====================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                        =
=                                                                  =
=  Clock target:   8.5 ns (117.6 MHz)                              =
=  Timing:         setup slack +0.43 ns, hold slack +0.31 ns       =
=  Fmax:           123.9 MHz                                       =
=  Cells:          113729 standard cells, 23380 flip-flops         =
=  Cell area:      1,161,500 um^2 in 2,840,070 um^2 of core (41%)  =
=  Power:          250.4 mW (default activity)                     =
=  DRC:            clean                                           =
=  LVS:            netlists match                                  =
====================================================================
```

The die is 1.69 x 1.69 mm. The caches are 1 KB each, in flip-flops like
everything else (the bundled SRAM macros aren't usable, `asic/sram_probe/`;
SRAM comes back with Phase 8 of `plan.md`): 23,000 flip-flops against the
pipeline's 2,500, and six times its cell area.

![The routed chip](../asic/chip_layout.webp)

### Cache size

Synthesized cell area, before placement, and performance over 10-cycle
memory:

| Caches (each) | Cells | Flip-flops | Area | CoreMark/MHz | DMIPS/MHz | Embench/MHz |
|---|---|---|---|---|---|---|
| **1 KB** | 66,305 | 23,383 | 0.99 mm² | 2.565 | 0.846 | 0.47 |
| 2 KB | 115,047 | 42,896 | 1.78 mm² | 2.661 | 1.219 | 0.60 |
| 4 KB, the simulated SoC's | - | - | - | 2.728 | 1.391 | 0.77 |

2 KB is much better on the larger programs, which CoreMark doesn't show,
for 1.8 times the area and runs about twice as long. 1 KB was taken, as
planned: flip-flop caches are a stepping stone to SRAM.

### Clock

117.6 MHz, down from the pipeline's 135: fetch's loop now goes through the
instruction cache's tag compare and an array read made of multiplexers, and
the longest paths to the AXI4 pins pay the clock tree's delay plus the 20%
of the cycle left to the outside.

| Run | Setup slack |
|---|---|
| 10 ns, the platform's placement density (0.6) | +0.57 after global routing; detail routing slow to converge, stopped |
| 8.5 ns, density 0.45 | -0.06 |
| **8.5 ns, the same, its UART divider for this clock** | **+0.43** |
| 8.7 ns | +0.19 |

The last three show the flow's noise: a few bits of a constant moved the
result by half a nanosecond, so smaller differences between runs mean
little. Within 0.15 ns of the worst path are three: the forwarded operands
into the multiplier's partial products, the data cache's address out to the
AXI4 address pins, and fetch's loop.

What it took:

- **Placement density 0.45** (and 35% utilization): the arrays' read
  multiplexers crowd the lowest metal. At 0.6 detail routing starts from
  some 60,000 violations, mostly shorts there, and converges slowly.
- **One-hot way select** in both caches, off fetch's longest path (cycle
  counts unchanged).

A 2-way instruction cache and a library without 4:1 multiplexer cells were
tried alongside and dropped: the default met timing and routed without
them, and 2-way costs 3.5% of CoreMark/MHz.

### Chip checks

- **DRC** (the same deck): clean. No routing or antenna violations.
- **LVS** (the same `asic/lvs.py`): the layout matches the netlist, and
  doesn't once two gates' outputs are swapped.
- **Gate-level simulation** (`make chip-test`): the routed netlist passes all
  70 tests and the FreeRTOS demo, with main memory outside, and 71 of 71 runs
  take the RTL's cycle counts. An XOR in the PC+4 adder turned into an OR
  fails tests: the first six all did, and the run was stopped there.

The planted DRC fault above wasn't repeated on the chip: it's the same deck,
and a run takes half an hour.

## The RV64 chip

`soc/chip.sv` at `XLEN = 64`, with Phase 7's return-address stack and the
instruction cache's early restart (`make -C asic DESIGN=chip XLEN=64`; `...
XLEN=64 drc lvs`, `... XLEN=64 test`), 1 KB caches each, at 10.5 ns:

```
====================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                        =
=                                                                  =
=  Clock target:   10.5 ns (95.2 MHz)                              =
=  Timing:         setup slack +0.44 ns, hold slack +0.22 ns       =
=  Fmax:           99.4 MHz                                        =
=  Cells:          167443 standard cells, 31156 flip-flops         =
=  Cell area:      1,645,010 um^2 in 4,077,490 um^2 of core (40%)  =
=  Power:          284.4 mW (default activity)                     =
=  DRC:            clean                                           =
=  LVS:            netlists match                                  =
====================================================================
```

The die is 2.02 x 2.02 mm. Its checks:

- **DRC**: clean (KLayout, 47 minutes and 20 GB of memory). No routing or
  antenna violations.
- **LVS** (`asic/lvs.py`): the layout matches the netlist.
- **Gate-level simulation**: the routed netlist passes all 90 RV64 tests
  and the FreeRTOS demo, main memory outside, and 91 of 91 runs take the
  RTL's cycle counts.

The same chip without the cache features (no early restart) met 10.5 ns
with +0.56 ns: early restart costs 0.12 ns and 0.3% of cell area, inside the
flow's run-to-run noise, for 9.6% fewer cycles at these cache sizes. The
worst path in both is fetch's loop, through the instruction cache's tag
compare - 56 bits wide at RV64, where fewer stored address bits would do.
The 1 KB caches in flip-flops are three quarters of the area (31,100
flip-flops against the pipeline's 4,900) and of the power: SRAM caches
are next (`plan.md`, Phase 8). The RV32 chip above was built before Phase 7.

![The routed RV64 chip](../asic/chip64_layout.webp)

## Not covered yet

Timing at the typical corner only (25 °C, 1.8 V); power at ORFS's default
switching activity; ORFS's KLayout decks rather than the full SKY130
sign-off (Magic and Netgen on the complete PDK); memories as SRAM macros.
For a chip that's actually made: pads, a main memory over few pins (QSPI
PSRAM or HyperRAM behind a controller on the chip), and a programmable UART
divider - its bit time is fixed at synthesis. Not in CI: the image is 7 GB,
and a run takes 10 minutes (the pipeline) or 80 (the chip).
