# ASIC: SkyWater SKY130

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
make -C asic drc lvs      # sign-off checks (~2 min each)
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
  makes it fail.
- **Equivalence** (ORFS): the netlist after resizing and after routing is
  identical to the synthesized one. No antenna violations.
- **Gate-level simulation** (`make asic-test`): the routed netlist, with
  models Yosys builds from the cells' Liberty file, runs all 67 tests
  with the RTL's cycle counts. A flipped XOR in the PC+4 adder fails 3
  tests; one in the branch predictor fails none and only changes cycle
  counts, as formal verification says it must.

## Not covered yet

Timing at the typical corner only (25 °C, 1.8 V); power at ORFS's default
switching activity; ORFS's KLayout decks rather than the full SKY130
sign-off (Magic and Netgen on the complete PDK); memories as SRAM macros.
Not in CI: the image is 7 GB and a run takes ~10 minutes.
