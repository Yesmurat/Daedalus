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
=  Timing:         setup slack +0.62 ns, hold slack +0.38 ns     =
=  Fmax:           119.3 MHz                                     =
=  Cells:          52808 standard cells, 5321 flip-flops         =
=  Cell area:      469,771 um^2 in 1,025,380 um^2 of core (46%)  =
=  Power:          76.0 mW (default activity)                    =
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
it met with 0.62 ns to spare, and the clock wasn't pushed. The worst path
runs from EX's forwarding select through the forwarded first operand and
the jump target adder (`jalr`'s rs1 + offset) into EX/MEM. (The 32-bit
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
=  Clock target:   10.5 ns (95.2 MHz)                              =
=  Timing:         setup slack +0.75 ns, hold slack +0.30 ns       =
=  Fmax:           102.6 MHz                                       =
=  Cells:          143383 standard cells, 30449 flip-flops         =
=  Cell area:      1,618,440 um^2 in 3,966,670 um^2 of core (41%)  =
=  Power:          276.4 mW (default activity)                     =
=  DRC:            clean                                           =
=  LVS:            netlists match                                  =
====================================================================
```

The die is 2.00 x 2.00 mm. Its checks:

- **DRC**: clean (KLayout, 33 minutes and 19 GB of memory). No routing or
  antenna violations.
- **LVS** (`asic/lvs.py`): the layout matches the netlist, and doesn't once
  two gates' outputs are swapped.
- **Gate-level simulation** (`make chip-test`): the routed netlist passes
  all 90 tests and the FreeRTOS demo, main memory outside, and 91 of 91
  runs take the RTL's cycle counts.

Timing repair aims 1.0 ns past the clock, as for the pipeline: at the
flow's 0.5 the same chip met 10.5 ns by 0.44 ns once and missed by 0.27
another time. The worst path is the forwarded second operand through the
ALU into EX/MEM; in earlier builds it was fetch's loop, through the
instruction cache's tag compare - 56 bits wide, where fewer stored address
bits would do. Without the instruction cache's early restart the chip met
10.5 ns with 0.12 ns more (at 0.5): inside the flow's run-to-run noise, for
9.6% fewer cycles at these cache sizes. What it took to route:

- **Placement density 0.45** (and 35% utilization): the arrays' read
  multiplexers crowd the lowest metal. At the platform's 0.6, detail
  routing starts from some 60,000 violations, mostly shorts there, and
  converges slowly.
- **One-hot way select** in both caches, off fetch's longest path (cycle
  counts unchanged).

The 1 KB caches in flip-flops are three quarters of the area (30,400
flip-flops against the pipeline's 5,300) and of the power; with RAM macros
instead, below, the chip keeps its clock at 14% less area and 70% less
power.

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
| `ram_32x64m64` | instruction data | 758 x 90 µm | 2.46 ns |
| `ram_16x56m56` | instruction tags | 640 x 46 µm | 1.97 ns |
| `ram_64x64m8` | data, byte writes | 809 x 177 µm | 2.95 ns |
| `ram_32x55m55` | data tags | 659 x 90 µm | 2.37 ns |

Reads are at a 0.054 pF load, from each macro's extracted parasitics
(`asic/ram/timing.tcl`). `asic/ram/gen.tcl` adds what the generator
doesn't do:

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
=  Clock target:   10.5 ns (95.2 MHz)                            =
=  Timing:         setup slack +0.31 ns, hold slack +0.18 ns     =
=  Fmax:           98.1 MHz                                      =
=  Cells:          82462 standard cells, 6950 flip-flops         =
=  Cell area:      598,837 um^2 in 3,527,560 um^2 of core (40%)  =
=  Power:          69.6 mW (default activity)                    =
=  DRC:            clean                                         =
=  LVS:            netlists match                                =
==================================================================
```

Cell area is the standard cells outside the macros; with the 12 macros,
1.394 mm². The power leaves the macros out, as their timing models carry
none; timed alone with the same default activity they add 13.3 mW.

| 1 KB caches | Flip-flops | RAM macros |
|---|---|---|
| Flip-flops | 30,449 | 6,950 (23,488 bits in the macros) |
| Area, cells and macros | 1.618 mm² | 1.394 mm² |
| Power (default activity) | 276.4 mW | 83 mW |
| Clock | 10.5 ns, +0.75 | 10.5 ns, +0.31 |

The die is 1.90 x 1.90 mm, set by hand and not yet shrunk. The macros sit
in pairs along the core's left edge, pins facing a routing channel
(`asic/rams_place.tcl`), with their own power stripes
(`asic/pdn_rams.tcl`). Its checks:

- **DRC**: clean (KLayout, 30 minutes and 13 GB of memory). No routing or
  antenna violations.
- **LVS**: the layout matches the netlist, each macro's cells included
  (`asic/lvs.py` joins a macro's substrate to its ground).
- **Gate-level simulation**: the routed netlist, the macros' gate netlists
  inside it, passes all 90 tests and the FreeRTOS demo, and 91 of 91
  runs take the RTL's cycle counts.

Two things it took to meet the clock:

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
  measured; area and power didn't change. Rebuilt, it met by 0.31 ns, the
  worst path then from a data tag RAM through the miss stall to the
  instruction tag RAM's address.

![The routed chip with RAM caches](../asic/chip_ram_layout.webp)

Not done yet: 4 KB caches in macros (their shapes are in
`asic/ram/shapes.mk`), and a die fitted to the design.

## Power

The reports above take ORFS's default switching activity, a rule of thumb.
`make -C asic power DESIGN=chip RAMS=1` (~12 min) measures it instead: the
routed netlist runs CoreMark in the chip's testbench, which records how
often every net toggles over 100,000 cycles (a SAIF file, `+SAIF=` in
`sim/chip_main.cpp`, 1.05 ms at 95 MHz), and OpenROAD reports the power
with those rates (`asic/power.tcl`):

```
== activity from /work/asic/build/power_base_ram1k.saif
Annotated 178711 pin activities.
Group                  Internal  Switching    Leakage      Total
Sequential             3.05e-02   1.01e-03   7.23e-08   3.15e-02  38.0%
Combinational          4.93e-03   1.41e-02   1.59e-07   1.90e-02  23.0%
Clock                  1.79e-02   1.44e-02   1.40e-08   3.23e-02  39.0%
Total                  5.34e-02   2.95e-02   2.45e-07   8.29e-02 100.0%
```

| RAM chip, standard cells | Default activity | CoreMark |
|---|---:|---:|
| Clock tree | 32.3 mW | 32.3 mW |
| Flip-flops | 30.9 mW | 31.5 mW |
| Logic | 6.3 mW | 19.0 mW |
| Total | 69.6 mW | 82.9 mW |

A window 1.2 million cycles later gives the same within 0.3%. The logic
takes three times the rule of thumb; the clock tree and the flip-flops
cost the same either way, since the clock toggles every cycle whatever the
program does. Together they're three quarters of the power. Most of it
clocks flip-flops that keep their value: 5,685 of the 6,950 are enable
flip-flops (`edfxtp`), clocked every cycle whether they load or not -
26 mW by themselves. By block (the flip-flops' own power, without the clock
tree driving them):

| Block | Flip-flops | Power |
|---|---:|---:|
| Register file | 1,984 | 8.9 mW |
| Multiplier | 879 | 4.0 mW |
| Data cache | 545 | 2.6 mW |
| Branch predictor | 526 | 2.4 mW |
| ID/EX | 401 | 2.2 mW |
| CSR unit | 450 | 1.8 mW |
| Instruction cache | 394 | 1.6 mW |
| EX/MEM | 316 | 1.5 mW |

The register file writes at most one of its 31 registers a cycle, and
clocks all of them. Leakage is under a microwatt. The RAM macros are left
out, as in the flow's report: in simulation their cells are cache_ram's
model, and their timing models carry no power (at default activity, timed
alone, 13.3 mW).

## Not covered yet

Timing at the typical corner only (25 °C, 1.8 V); the RAM macros' power at
default activity; ORFS's KLayout decks rather than the full SKY130
sign-off (Magic and Netgen on the complete PDK); true SRAM bit cells (the
caches' macros are standard cells).
For a chip that's actually made: pads, a main memory over few pins (QSPI
PSRAM or HyperRAM behind a controller on the chip), and a programmable UART
divider - its bit time is fixed at synthesis. Not in CI: the image is 7 GB,
and a run takes 10 minutes (the pipeline) or 80 (the chip).
