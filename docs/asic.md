# ASIC: SkyWater SKY130

Both flows use [OpenROAD-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts)
(ORFS) in [SkyWater SKY130](https://github.com/google/skywater-pdk), an
open 130 nm process: Yosys onto the `sky130hd` cells, OpenROAD for place
and route, KLayout for the GDS and sign-off. ORFS runs in Docker
(`asic/Dockerfile`), so Docker is all you need.

## The pipeline

`make asic` takes the pipeline alone (`rtl/core/riscv.sv`, a hard macro with
its memory buses as pins) to GDSII in under an hour; `make -C asic drc lvs`
signs it off, `make asic-test` runs the riscv-tests on the routed netlist.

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

About 1 x 1 mm; half the flip-flops are the register file and the branch
predictor's table. The worst path is EX's: the forwarded operand into the
data address adder. Timing repair aims 1.0 ns past zero
(`SETUP_SLACK_MARGIN`, `asic/pipeline/config.mk`), as detail routing takes
some back; 8 ns misses by 0.05 ns.

![The routed core](images/pipeline_layout.webp)

## Checks

Each shown to fail on a planted fault:

- **DRC** (KLayout, ORFS's deck): clean; an added met1 spacing violation
  is caught.
- **LVS** (KLayout): matches; cross-wiring two gates fails it.
  `asic/common/lvs.py` replaces the deck's clean-up step, which took hours
  on the chip's 300,000 filler and tap cells.
- **Equivalence**: the netlist after resizing and routing matches the
  synthesized one. No antenna violations.
- **Gate-level simulation** (`make asic-test`): the routed netlist runs all
  tests with the RTL's cycle counts; a flipped XOR in the PC+4 adder fails.

## The chip

`soc/chip.sv`: the core with 2 KB caches (both 4-way), the peripherals and a reset
synchronizer; main memory is off chip. Pins: clock, asynchronous reset,
the AXI4 master, the UART and 8 LEDs.

```
make chip                 # the RAM macros (asic/ram) if needed, then RTL -> GDSII
make chip-signoff         # DRC and LVS
make chip-test            # the tests and FreeRTOS on the routed netlist
```

Each cache array is a RAM macro (`rtl/cache/cache_ram.sv` is its model)
from OpenROAD's `generate_ram`: a flip-flop per bit, words clock-gated,
read through and-or trees - standard cells, so the standard DRC and LVS
work on them. Each is DRC-clean, matches its netlist, and reads back what
the model does over 200,000 random cycles (`make -C asic/ram check`,
`make -C sim/ram`).

| Macro | Array (one way) | Size | Read, clock to Q |
|---|---|---|---|
| `ram_64x64m64` | instruction data | 735 x 177 µm | 3.49 ns |
| `ram_64x64m8` | data, byte writes | 809 x 177 µm | 3.46 ns |
| `ram_32x23m23` | instruction and data tags | 306 x 90 µm | 2.55 ns |

`asic/ram/gen.tcl` adds what the generator lacks: an and-or read with
stronger cells (its tristate read took 5.9 ns), a clock buffer per 64
clock gates, a buffer on every read bit, reachable side pins, and LVS
labels and via fixes (`label_nets.py`, `fix_vias.py`). `asic/ram/route.tcl`
routes each macro again in a fresh process, on met1 to met3 only: the
chip's met4 power stripes run over the macros, and the Makefile rejects a
macro with a met4 wire.

```
==================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                      =
=                                                                =
=  Clock target:   9.3 ns (107.5 MHz)                            =
=  Timing:         setup slack +0.58 ns, hold slack +0.16 ns     =
=  Fmax:           114.7 MHz                                     =
=  Cells:          93747 standard cells, 7371 flip-flops         =
=  Cell area:      661,727 um^2 in 4,466,000 um^2 of core (44%)  =
=  Power:          89.1 mW (default activity)                    =
=  DRC:            clean                                         =
=  LVS:            netlists match                                =
==================================================================
```

With the 16 macros, 1.973 mm²; the macros add about 24 mW, not in the
report. The die is 2.40 x 1.90 mm, the data cache's macros in a column
along its left edge and the instruction cache's, mirrored, along its right
(`asic/chip/rams_place.tcl`). DRC and LVS are clean, and the routed
netlist passes all 92 tests and FreeRTOS, every run with the RTL's cycle
counts.

The clock is 9.3 ns (`asic/chip/clock.mk`, which also sets the rate the
UART's bit time is worked out from). At 8.5 ns the 2 KB chip misses by
0.66 ns, on the fetch loop: the instruction RAM's read (64 words now) into
the next fetch address. The 1 KB chip met 8.5 ns (117.6 MHz) in 1.306 mm²;
`make chip KB=1 CLOCK_PERIOD=8.5` builds it, though its UART then assumes
9.3 ns. Caches in flip-flops, the chip's first form, took 11% more area
and 68% more power at 9 ns, and missed 8.5 ns.

What closed timing at 1 KB, mostly on paths from the data cache's tag RAMs:
registered AXI4 outputs; a 1.2 ns setup margin, for wires detouring
around the macros; 32-bit physical tags; illegal CSR accesses decided in
ID; placement density 0.40; more antenna repair (`asic/chip/antenna.tcl`);
and a 0.3 ns hold margin for AXI read data into the instruction RAMs.

![The routed chip with RAM caches](images/chip_layout.webp)

## Power

`make -C asic power DESIGN=chip` (~12 min) runs CoreMark on the routed
netlist, records every net's activity (a SAIF file), and reports power at
those rates (`asic/chip/power.tcl`):

| The chip, standard cells | Default activity | CoreMark |
|---|---:|---:|
| Clock tree | 39.3 mW | 39.3 mW |
| Flip-flops | 37.7 mW | 37.4 mW |
| Logic | 12.1 mW | 24.3 mW |
| Total | 89.1 mW | 101 mW |

Three quarters is clocking flip-flops, most of which keep their value: the
register file alone is about 10 mW. Leakage is under a microwatt.

## Not covered yet

Sign-off at the typical corner only (25 °C, 1.8 V): at the slow corner
(100 °C, 1.6 V) the chip needs about 17.3 ns, at the fast one it passes;
the macros' power at measured activity; full SKY130 sign-off (Magic, Netgen); pads, an off-chip memory
controller, a programmable UART divider. Not in CI: the image is 7 GB and
the chip takes hours.
