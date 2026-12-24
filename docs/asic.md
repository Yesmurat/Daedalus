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
make asic                 # RTL -> GDSII, then this summary (under an hour)
make -C asic drc lvs      # sign-off checks
make asic-test            # riscv-tests on the routed netlist
```

It's the pipeline alone, as a hard macro: memory buses are pins, the register
file and branch predictor are flip-flops.

```
==================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                      =
=                                                                =
=  Clock target:   8.5 ns (117.6 MHz)                            =
=  Timing:         setup slack +0.25 ns, hold slack +0.38 ns     =
=  Fmax:           121.2 MHz                                     =
=  Cells:          53227 standard cells, 5323 flip-flops         =
=  Cell area:      486,223 um^2 in 1,019,840 um^2 of core (48%)  =
=  Power:          72.6 mW (default activity)                    =
=  DRC:            clean                                         =
=  LVS:            netlists match                                =
==================================================================
```

The die is about 1 x 1 mm. Half the flip-flops are the register file (31
registers of 64 bits) and the branch predictor's table.

![The routed core](../asic/layout.webp)

## Speed

ORFS works only as hard as the clock it's asked for (`CLOCK_PERIOD=<ns>`).
Timing repair aims 1.0 ns past zero (`SETUP_SLACK_MARGIN`,
`asic/config.mk`), since detailed routing takes back some that nothing
repairs afterwards: aiming 0.5 ns past, 9 ns missed by 0.17 ns; aiming 1.0,
it met with 0.58 ns to spare, 8.5 ns (the clock now) with 0.25 ns, and 8 ns
missed by 0.05 ns. The worst path
is EX's: the forwarded first operand into the data cache's address adder,
with the ALU and the jump target adder close behind. Until the check for
illegal CSR accesses moved to ID, it ran from a CSR instruction in MEM
through that check and the trap redirect to the fetch address; the same
path then had 2.43 ns to spare at 9 ns. (The 32-bit
pipeline closed 7.4 ns, 135 MHz; its timing history is in this file at the
`rv32-final` tag.)

## Checks

Each also shown to fail on a planted fault:

- **DRC** (KLayout, ORFS's sky130hd deck: metal, via and grid rules; the
  standard cells come pre-verified): clean. A met1 spacing violation added
  to the GDS is caught.
- **LVS** (KLayout): the layout matches the netlist. Cross-wiring two gates
  makes it fail. The deck is ORFS's with one step replaced (`asic/lvs.py`):
  its netlist clean-up removes the filler and tap cells one at a time, in
  quadratic time - many hours for the chip's 300,000. Flattening those
  empty cells removes the same ones at once.
- **Equivalence** (ORFS): the netlist after resizing and after routing is
  identical to the synthesized one. No antenna violations.
- **Gate-level simulation** (`make asic-test`): the routed netlist, with
  models Yosys builds from the cells' Liberty file, runs all the tests
  with the RTL's cycle counts. A flipped XOR in the PC+4 adder fails
  tests; one in the branch predictor fails none and only changes cycle
  counts, as formal verification says it must.

## The chip

`soc/chip.sv`: the core with its L1 caches (1 KB each), the peripherals
(UART, LEDs, timer, software interrupt), and a reset synchronizer. Main
memory is off the chip. Its pins are the clock, an asynchronous active-low
reset, the AXI4 master, the UART's output and 8 LEDs.

```
make chip                 # RTL -> GDSII (~60 min)
make chip-signoff         # DRC and LVS (~50 min)
make chip-test            # the tests and FreeRTOS on the routed netlist (~10 min)
```

With the caches in flip-flops, the default, signed off at 9 ns:

```
====================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                        =
=                                                                  =
=  Clock target:   9 ns (111.1 MHz)                                =
=  Timing:         setup slack +0.48 ns, hold slack +0.36 ns       =
=  Fmax:           117.3 MHz                                       =
=  Cells:          130268 standard cells, 26259 flip-flops         =
=  Cell area:      1,455,550 um^2 in 3,496,750 um^2 of core (42%)  =
=  Power:          282.8 mW (default activity)                     =
=  DRC:            clean                                           =
=  LVS:            netlists match                                  =
====================================================================
```

The die is 1.87 x 1.87 mm. Its checks:

- **DRC**: clean (KLayout, 30 minutes). No routing or antenna
  violations.
- **LVS** (`asic/lvs.py`): the layout matches the netlist, and doesn't once
  two gates' outputs are swapped.
- **Gate-level simulation** (`make chip-test`): the routed netlist passes
  all 92 tests and the FreeRTOS demo, main memory outside, and 93 of 93
  runs take the RTL's cycle counts.

It stays at 9 ns: at the RAM-macro build's 8.5 ns it misses by 0.11 ns,
and by 0.21 ns at placement density 0.40, its slack gone already after
global routing. `make chip` keeps 9 ns for it, but the netlist has the
UART's bit time for the clock rate in `asic/chip_clock.mk`, now 117.6 MHz:
rebuilding it, or `make chip-test` on it, takes the 9 ns build's
`CHIP_CLK_HZ := 111111111` there.

Timing repair aims 1.0 ns past the clock, as for the pipeline: at the
flow's 0.5 the same chip met 10.5 ns by 0.44 ns once and missed by 0.27
another time. The worst path is the forwarded first operand through the
ALU. Until the caches stored 32-bit physical
addresses (tags of 24 and 23 bits instead of 56 and 55; the
[architecture](architecture.md) has the rest) the chip was signed off at
10.5 ns, 95 MHz. Without the instruction cache's early restart the chip
met 10.5 ns with 0.12 ns more (at 0.5): inside the flow's run-to-run
noise, for 9.6% fewer cycles at these cache sizes. What it took to route:

- **Placement density 0.45** (and 35% utilization): the arrays' read
  multiplexers crowd the lowest metal. At the platform's 0.6, detail
  routing starts from some 60,000 violations, mostly shorts there, and
  converges slowly.
- **One-hot way select** in both caches, off fetch's longest path (cycle
  counts unchanged).

The 1 KB caches in flip-flops are two thirds of the area (26,300
flip-flops against the pipeline's 5,300) and three quarters of the power;
with RAM macros instead, below, the chip met the same 9 ns at 11% less area
and 68% less power, and it closes 8.5 ns too.

![The routed chip](../asic/chip_layout.webp)

## RAM caches

The same chip with each cache array in a RAM macro of its own
(`RAMS=1`, Phase 8): `rtl/cache/cache_ram.sv` is one way's data or tags -
a behavioral model in simulation, a macro in the chip. The macros come from
OpenROAD's `generate_ram` (in the ORFS image): a flip-flop per bit, words
clock-gated, read through and-or trees, placed in a regular array - so the
standard cells' DRC and LVS work on them, unlike SRAM bit cells.

```
make -C asic/ram KB=1                          # the four macros
make -C asic/ram check                         # DRC and LVS on each
make -C sim/ram                                # each netlist against cache_ram's model
make -C asic DESIGN=chip RAMS=1                # the chip (~55 min)
make -C asic DESIGN=chip RAMS=1 drc lvs test
```

| Macro | Array (one way) | Size | Read, clock to Q |
|---|---|---|---|
| `ram_32x64m64` | instruction data | 759 x 90 µm | 2.90 ns |
| `ram_16x24m24` | instruction tags | 301 x 46 µm | 1.95 ns |
| `ram_64x64m8` | data, byte writes | 809 x 177 µm | 3.52 ns |
| `ram_32x23m23` | data tags | 306 x 90 µm | 2.63 ns |

Reads are the slowest bit, rising or falling, at a 0.054 pF load, from
each macro's extracted parasitics (`asic/ram/timing.tcl`).
`asic/ram/gen.tcl` adds what the generator doesn't do:

- an and-or read with stronger cells (its tristate read lines took 5.9 ns);
- a clock buffer per 64 clock gates (one pin drove 2.9 pF);
- a buffer on every read bit, so the read doesn't depend on the chip's
  wiring;
- side pins with their own wiring to the edge, reachable from outside;
- well connections and net labels, for LVS (`label_nets.py`);
- a fix for pin vias the router leaves 5 nm off their pin (`fix_vias.py`).

Every macro is DRC-clean, matches its netlist (LVS), and reads back what
cache_ram's model does over 200,000 random cycles (`sim/ram`).

```
==================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                      =
=                                                                =
=  Clock target:   8.5 ns (117.6 MHz)                            =
=  Timing:         setup slack +0.06 ns, hold slack +0.30 ns     =
=  Fmax:           118.5 MHz                                     =
=  Cells:          85420 standard cells, 6856 flip-flops         =
=  Cell area:      637,655 um^2 in 3,527,560 um^2 of core (37%)  =
=  Power:          89.0 mW (default activity)                    =
=  DRC:            clean                                         =
=  LVS:            netlists match                                =
==================================================================
```

Cell area is the standard cells outside the macros; with the 12 macros,
1.306 mm². The power leaves the macros out, as their timing models carry
none; timed alone with the same default activity they add 13.6 mW at 9 ns,
about 14.4 mW at 8.5.

| 1 KB caches, both at 9 ns | Flip-flops | RAM macros |
|---|---|---|
| Flip-flops | 26,259 | 6,856 (19,392 bits in the macros) |
| Area, cells and macros | 1.456 mm² | 1.290 mm² |
| Power (default activity) | 282.8 mW | 90 mW |
| Clock | 9 ns, +0.48 | 9 ns, +0.62 |

The die is 1.90 x 1.90 mm, set by hand and not yet shrunk. The macros sit
in pairs along the core's left edge, pins facing a routing channel
(`asic/rams_place.tcl`), with their own power stripes
(`asic/pdn_rams.tcl`). Its checks:

- **DRC**: clean (KLayout, 31 minutes; its deck has no antenna rules). No
  routing or antenna violations (OpenROAD's check, `drt_antennas.log`).
- **LVS**: the layout matches the netlist, each macro's cells included
  (`asic/lvs.py` joins a macro's substrate to its ground).
- **Gate-level simulation**: the routed netlist, the macros' gate netlists
  inside it, passes all 92 tests and the FreeRTOS demo, and 93 of 93
  runs take the RTL's cycle counts.

What it took to meet the clock:

- **The AXI4 master's outputs registered.** A miss's address went from
  the data cache's tag RAM through the hit logic to the chip's pins in one
  cycle (-1.34 ns at 11 ns). Now every AXI4 output comes from a flip-flop,
  for a cycle per bus request: 0.05% of CoreMark, 1% of Embench.
- **A 1.2 ns setup margin** (`SETUP_SLACK_MARGIN`; the flow's default is
  0.5). The worst path, a data-cache tag RAM through the hit logic into the
  load result, met by 0.38 ns after global routing and missed by 0.84 after
  detail routing: a few of its long wires detour around the macros and
  pick up 25-50% more capacitance than the estimate the timing repair
  works from, though over all wires the estimate is within 5%. The flow
  doesn't repair timing after detail routing, so the margin is the gap
  measured; area and power didn't change. Rebuilt, it met 10.5 ns by
  0.31 ns, the worst path then from a data tag RAM through the miss stall
  to the instruction tag RAM's address.
- **Tags of 32-bit physical addresses**: 24 and 23 bits, not 56 and 55.
  At 9 ns the old tags missed by 0.05 ns, the data tag RAM's compare still
  the worst path. With the shorter tags the tag RAMs read 0.1-0.2 ns
  sooner and the compares are less than half as wide; the chip met 9 ns
  by 0.16 ns, its worst path now the core's own, from a CSR instruction in
  MEM through the CSR unit and the trap redirect to the fetch address.
- **More antenna repair** (`asic/antenna.tcl`, run after detail routing).
  The route step's five rounds of repair left three wires over their
  antenna limits, one 1.9 times over. Six more rounds, each aiming 20%
  under the limits and rerouting what changed, left none, for 868 more
  cells (diodes and buffers) and 0.06 ns of slack: the chip met 9 ns by
  0.10 ns.
- **Illegal CSR accesses found in Decode** (`rtl/common/csr_check.sv`).
  Whether a CSR exists and may be written follows from the instruction
  alone, but it was worked out in MEM, ahead of the trap redirect and the
  fetch address: the worst path since the shorter tags. Decided in ID and
  carried down as any other illegal instruction, it leaves that path
  2.59 ns to spare, with every program's cycle count unchanged.
- **Placement density 0.40**, not the flip-flop build's 0.45. With the CSR
  change the chip missed by 0.27 ns at 0.45, on an untouched path from an
  instruction tag RAM; at 0.40 it met 9 ns by 0.62 ns. The RTL before
  the change gained from it too (+0.39 ns, against +0.10). The same path's
  slack moves by up to a nanosecond from one build to the next, so one
  build says little about a change this small. The worst path was then
  EX's, the first operand through forwarding into the multiplier's first
  stage.
- **A 0.3 ns hold margin** (`HOLD_SLACK_MARGIN`; the flow's default is 0),
  for 8.5 ns. The chip met setup there by 0.23 ns, but 42 paths missed hold
  by up to 0.11 ns: AXI read data from the pins straight into the
  instruction data RAMs, whose data pins hold 1.23 ns past the clock. Hold
  repair after global routing found nothing to fix, and the rerouting
  after the setup repair shortened those paths. Repairing hold 0.3 ns past
  zero left none, at the same area: the chip meets 8.5 ns by 0.06 ns, hold
  by 0.30 ns. Its worst path is a data tag RAM through the hit logic into
  the load result again.

![The routed chip with RAM caches](../asic/chip_ram_layout.webp)

Not done yet: 4 KB caches in macros (their shapes are in
`asic/ram/shapes.mk`), and a die fitted to the design.

## Power

The reports above take ORFS's default switching activity, a rule of thumb.
`make -C asic power DESIGN=chip RAMS=1` (~12 min) measures it instead: the
routed netlist runs CoreMark in the chip's testbench, which records how
often every net toggles over 100,000 cycles (a SAIF file, `+SAIF=` in
`sim/chip_main.cpp`, 0.85 ms at 117.6 MHz), and OpenROAD reports the power
with those rates (`asic/power.tcl`):

```
== activity from /work/asic/build/power_base_ram1k.saif
Annotated 179891 pin activities.
Group                  Internal  Switching    Leakage      Total
Sequential             3.72e-02   1.01e-03   7.12e-08   3.82e-02  36.6%
Combinational          8.21e-03   1.77e-02   1.77e-07   2.59e-02  24.8%
Clock                  2.28e-02   1.76e-02   1.43e-08   4.04e-02  38.6%
Total                  6.81e-02   3.63e-02   2.62e-07   1.04e-01 100.0%
```

| RAM-macro SoC, standard cells | Default activity | CoreMark |
|---|---:|---:|
| Clock tree | 40.4 mW | 40.4 mW |
| Flip-flops | 37.8 mW | 38.2 mW |
| Logic | 10.9 mW | 25.9 mW |
| Total | 89.0 mW | 104 mW |

Power grows with the clock: CoreMark took 82.9 mW at 10.5 ns and 97.1 mW
at 9 ns, and 97.1 mW x 9/8.5 is 102.8 mW; the rest is the 2.6% more cell
area that 8.5 ns took.

A window 1.2 million cycles later gave the same within 0.3% (at 10.5 ns).
The logic takes 2.4 times the rule of thumb (nearly five times at 9 ns);
the clock tree and the flip-flops cost the same either way, since the
clock toggles every cycle whatever the program does. Together they're
three quarters of the power. Most of it clocks flip-flops that keep their
value: 5,591 of the 6,856 are enable flip-flops (`edfxtp`), clocked every
cycle whether they load or not - 30 mW by themselves at 9 ns. By block
(the flip-flops' own power, without the clock tree driving them, at 9 ns):

| Block | Flip-flops | Power |
|---|---:|---:|
| Register file | 1,984 | 10.4 mW |
| Multiplier | 879 | 4.6 mW |
| Data cache | 513 | 2.9 mW |
| Branch predictor | 526 | 2.8 mW |
| ID/EX | 402 | 2.5 mW |
| CSR unit | 450 | 2.1 mW |
| EX/MEM | 316 | 1.7 mW |
| Instruction cache | 362 | 1.7 mW |

The register file writes at most one of its 31 registers a cycle, and
clocks all of them. Leakage is under a microwatt. The RAM macros are left
out, as in the flow's report: in simulation their cells are cache_ram's
model, and their timing models carry no power (at default activity, timed
alone, 13.6 mW at 9 ns).

## Not covered yet

Timing at the typical corner only (25 °C, 1.8 V); the RAM macros' power at
default activity; ORFS's KLayout decks rather than the full SKY130
sign-off (Magic and Netgen on the complete PDK); true SRAM bit cells (the
caches' macros are standard cells).
For a chip that's actually made: pads, a main memory over few pins (QSPI
PSRAM or HyperRAM behind a controller on the chip), and a programmable UART
divider - its bit time is fixed at synthesis. Not in CI: the image is 7 GB,
and a run takes 10 minutes (the pipeline) or 80 (the chip).
