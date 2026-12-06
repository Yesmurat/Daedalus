# ASIC: SkyWater SKY130

`make asic` takes the core from RTL to GDSII in
[SkyWater SKY130](https://github.com/google/skywater-pdk), an open 130 nm
process, with
[OpenROAD-flow-scripts](https://github.com/The-OpenROAD-Project/OpenROAD-flow-scripts)
(ORFS): Yosys synthesis onto the `sky130hd` standard cells, OpenROAD's
floorplan, placement, clock tree, routing and timing repair, and KLayout
for the GDS and the sign-off checks. ORFS runs in Docker (its image pinned
by digest, plus KLayout - `asic/Dockerfile`), so Docker is all you need.

```
make asic                 # RTL -> GDSII, then this summary (~10 min)
make -C asic drc lvs      # sign-off checks (~2 min each)
make asic-test            # riscv-tests on the routed netlist
```

It's the core alone, as a hard macro: memory buses are pins, the register
file and branch predictor are flip-flops.

```
================================================================
=  SKY130 (sky130hd), OpenROAD-flow-scripts                    =
=                                                              =
=  Clock target:   7.8 ns (128.2 MHz)                          =
=  Timing:         setup slack +0.10 ns, hold slack +0.41 ns   =
=  Fmax:           129.8 MHz                                   =
=  Cells:          20010 standard cells, 2589 flip-flops       =
=  Cell area:      188,533 um^2 in 402,602 um^2 of core (47%)  =
=  Power:          37.5 mW (default activity)                  =
=  DRC:            clean                                       =
=  LVS:            netlists match                              =
================================================================
```

The die is 0.64 x 0.64 mm. About 80% of the power is flip-flops and their
clock tree - 1500 of the flip-flops are the register file and predictor,
which a real chip would put in SRAM.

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
| + memory stalls | **7.8 ns, 0.25 ns margin** | **+0.17 ns** | **met (131 MHz)** |

Timing repair aims 0.25 ns past zero (`SETUP_SLACK_MARGIN`,
`asic/config.mk`), since detailed routing takes back a little. The
critical path is the FPGA's: WB result, forwarding mux and ALU adder to the
data-memory address pin, which leaves a fifth of the cycle for the SRAM
(`asic/constraint.sdc`). The M extension made the core 50% bigger (14,387
to 21,819 cells), the wires longer, and the clock 4% slower.

## Checks

Each also shown to fail on a planted fault:

- **DRC** (KLayout, ORFS's sky130hd deck: metal, via and grid rules; the
  standard cells come pre-verified): clean. A met1 spacing violation added
  to the GDS is caught.
- **LVS** (KLayout): the layout matches the netlist. Cross-wiring two gates
  makes it fail.
- **Equivalence** (ORFS): the netlist after resizing and after routing is
  identical to the synthesized one. No antenna violations.
- **Gate-level simulation** (`make asic-test`): the routed netlist, with
  models Yosys builds from the cells' Liberty file, runs all 48 riscv-tests
  with the RTL's cycle counts. A flipped XOR in the PC+4 adder fails 3
  tests; one in the branch predictor fails none and only changes cycle
  counts, as formal verification says it must.

## Not covered yet

Timing at the typical corner only (25 °C, 1.8 V); power at ORFS's default
switching activity; ORFS's KLayout decks rather than the full SKY130
sign-off (Magic and Netgen on the complete PDK); memories as SRAM macros.
Not in CI: the image is 7 GB and a run takes ~10 minutes.
