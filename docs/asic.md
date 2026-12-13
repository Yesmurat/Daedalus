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
=  Clock target:   9 ns (111.1 MHz)                              =
=  Timing:         setup slack +0.58 ns, hold slack +0.40 ns     =
=  Fmax:           118.8 MHz                                     =
=  Cells:          52805 standard cells, 5323 flip-flops         =
=  Cell area:      473,365 um^2 in 1,025,380 um^2 of core (46%)  =
=  Power:          70.5 mW (default activity)                    =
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
it met with 0.58 ns to spare, and 8 ns missed by 0.05 ns. The worst path
runs from a CSR instruction in MEM through the CSR unit and the trap
redirect to the fetch address; EX's forwarding into the ALU and the jump
target adder is within a few tenths of a nanosecond of it. (The 32-bit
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

With the caches in flip-flops, the default:

```
====================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                        =
=                                                                  =
=  Clock target:   9 ns (111.1 MHz)                                =
=  Timing:         setup slack +0.54 ns, hold slack +0.22 ns       =
=  Fmax:           118.2 MHz                                       =
=  Cells:          131247 standard cells, 26259 flip-flops         =
=  Cell area:      1,464,350 um^2 in 3,497,610 um^2 of core (42%)  =
=  Power:          284.7 mW (default activity)                     =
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
  all 91 tests and the FreeRTOS demo, main memory outside, and 92 of 92
  runs take the RTL's cycle counts.

Timing repair aims 1.0 ns past the clock, as for the pipeline: at the
flow's 0.5 the same chip met 10.5 ns by 0.44 ns once and missed by 0.27
another time. The worst path is the forwarded first operand into the
multiplier's first stage. Until the caches stored 32-bit physical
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
with RAM macros instead, below, the chip keeps its clock at 11% less area
and 67% less power.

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
=  Clock target:   9 ns (111.1 MHz)                              =
=  Timing:         setup slack +0.10 ns, hold slack +0.15 ns     =
=  Fmax:           112.4 MHz                                     =
=  Cells:          86484 standard cells, 6856 flip-flops         =
=  Cell area:      631,110 um^2 in 3,527,560 um^2 of core (37%)  =
=  Power:          81.5 mW (default activity)                    =
=  DRC:            clean                                         =
=  LVS:            netlists match                                =
==================================================================
```

Cell area is the standard cells outside the macros; with the 12 macros,
1.300 mm². The power leaves the macros out, as their timing models carry
none; timed alone with the same default activity they add 13.6 mW.

| 1 KB caches | Flip-flops | RAM macros |
|---|---|---|
| Flip-flops | 26,259 | 6,856 (19,392 bits in the macros) |
| Area, cells and macros | 1.464 mm² | 1.300 mm² |
| Power (default activity) | 284.7 mW | 95 mW |
| Clock | 9 ns, +0.54 | 9 ns, +0.10 |

The die is 1.90 x 1.90 mm, set by hand and not yet shrunk. The macros sit
in pairs along the core's left edge, pins facing a routing channel
(`asic/rams_place.tcl`), with their own power stripes
(`asic/pdn_rams.tcl`). Its checks:

- **DRC**: clean (KLayout, 31 minutes; its deck has no antenna rules). No
  routing or antenna violations (OpenROAD's check, `drt_antennas.log`).
- **LVS**: the layout matches the netlist, each macro's cells included
  (`asic/lvs.py` joins a macro's substrate to its ground).
- **Gate-level simulation**: the routed netlist, the macros' gate netlists
  inside it, passes all 91 tests and the FreeRTOS demo, and 92 of 92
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
  cells (diodes and buffers) and 0.06 ns of slack: the chip meets 9 ns by
  0.10 ns.

![The routed chip with RAM caches](../asic/chip_ram_layout.webp)

Not done yet: 4 KB caches in macros (their shapes are in
`asic/ram/shapes.mk`), and a die fitted to the design.

## Power

The reports above take ORFS's default switching activity, a rule of thumb.
`make -C asic power DESIGN=chip RAMS=1` (~12 min) measures it instead: the
routed netlist runs CoreMark in the chip's testbench, which records how
often every net toggles over 100,000 cycles (a SAIF file, `+SAIF=` in
`sim/chip_main.cpp`, 0.9 ms at 111 MHz), and OpenROAD reports the power
with those rates (`asic/power.tcl`):

```
== activity from /work/asic/build/power_base_ram1k.saif
Annotated 180982 pin activities.
Group                  Internal  Switching    Leakage      Total
Sequential             3.51e-02   1.21e-03   7.12e-08   3.63e-02  36.8%
Combinational          7.60e-03   1.79e-02   1.75e-07   2.55e-02  25.8%
Clock                  2.02e-02   1.66e-02   1.36e-08   3.68e-02  37.3%
Total                  6.29e-02   3.57e-02   2.59e-07   9.87e-02 100.0%
```

| RAM-macro SoC, standard cells | Default activity | CoreMark |
|---|---:|---:|
| Clock tree | 36.8 mW | 36.8 mW |
| Flip-flops | 35.2 mW | 36.3 mW |
| Logic | 9.5 mW | 25.5 mW |
| Total | 81.5 mW | 98.7 mW |

At 10.5 ns, before the shorter tags, CoreMark took 82.9 mW: power grows
with the clock, and 82.9 mW x 111/95 is 96.7 mW.

A window 1.2 million cycles later gave the same within 0.3% (at 10.5 ns).
The logic takes nearly three times the rule of thumb; the clock tree and
the flip-flops cost the same either way, since the clock toggles every
cycle whatever the program does. Together they're three quarters of the
power. Most of it clocks flip-flops that keep their value: 5,591 of the
6,856 are enable flip-flops (`edfxtp`), clocked every cycle whether they
load or not - 30 mW by themselves. By block (the flip-flops' own power,
without the clock tree driving them):

| Block | Flip-flops | Power |
|---|---:|---:|
| Register file | 1,984 | 10.4 mW |
| Multiplier | 879 | 4.6 mW |
| Data cache | 513 | 3.0 mW |
| Branch predictor | 526 | 2.7 mW |
| ID/EX | 402 | 2.5 mW |
| CSR unit | 450 | 2.1 mW |
| EX/MEM | 316 | 1.8 mW |
| Instruction cache | 362 | 1.7 mW |

The register file writes at most one of its 31 registers a cycle, and
clocks all of them. Leakage is under a microwatt. The RAM macros are left
out, as in the flow's report: in simulation their cells are cache_ram's
model, and their timing models carry no power (at default activity, timed
alone, 13.6 mW).

## Not covered yet

Timing at the typical corner only (25 °C, 1.8 V); the RAM macros' power at
default activity; ORFS's KLayout decks rather than the full SKY130
sign-off (Magic and Netgen on the complete PDK); true SRAM bit cells (the
caches' macros are standard cells).
For a chip that's actually made: pads, a main memory over few pins (QSPI
PSRAM or HyperRAM behind a controller on the chip), and a programmable UART
divider - its bit time is fixed at synthesis. Not in CI: the image is 7 GB,
and a run takes 10 minutes (the pipeline) or 80 (the chip).
