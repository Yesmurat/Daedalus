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

`soc/chip.sv`: the core with 1 KB caches, the peripherals and a reset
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
| `ram_32x64m64` | instruction data | 759 x 90 µm | 2.90 ns |
| `ram_16x24m24` | instruction tags | 301 x 46 µm | 1.95 ns |
| `ram_64x64m8` | data, byte writes | 809 x 177 µm | 3.52 ns |
| `ram_32x23m23` | data tags | 306 x 90 µm | 2.63 ns |

`asic/ram/gen.tcl` adds what the generator lacks: an and-or read with
stronger cells (its tristate read took 5.9 ns), a clock buffer per 64
clock gates, a buffer on every read bit, reachable side pins, and LVS
labels and via fixes (`label_nets.py`, `fix_vias.py`).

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

With the 12 macros, 1.306 mm²; the macros add about 14 mW, not in the
report. Caches in flip-flops, the chip's first form, took 11% more area
and 68% more power at 9 ns, and missed 8.5 ns. The die is 1.90 x 1.90 mm,
the macros in pairs along its left edge (`asic/chip/rams_place.tcl`).
DRC and LVS are clean, and the routed netlist passes all 92 tests and
FreeRTOS, every run with the RTL's cycle counts.

What closed timing, mostly on paths from the data cache's tag RAMs:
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
| Clock tree | 40.4 mW | 40.4 mW |
| Flip-flops | 37.8 mW | 38.2 mW |
| Logic | 10.9 mW | 25.9 mW |
| Total | 89.0 mW | 104 mW |

Three quarters is clocking flip-flops, most of which keep their value: the
register file alone is about 10 mW. Leakage is under a microwatt.

## Not covered yet

The typical corner only (25 °C, 1.8 V); the macros' power at measured
activity; full SKY130 sign-off (Magic, Netgen); pads, an off-chip memory
controller, a programmable UART divider. Not in CI: the image is 7 GB and
the chip takes hours.
