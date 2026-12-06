# FPGA: synthesis, place and route, iCEBreaker

All with Ubuntu 24.04's open-source tools (Yosys 0.33, nextpnr 0.6,
IceStorm), as in CI.

## Synthesis

`make synth` runs the core (`riscv`, no memories) through Yosys twice:
technology-independent for generic gate counts, and `synth_ice40` for a
Lattice iCE40. Reports go to `synth/build/{generic,ice40}.stat`.

| | iCE40 | Generic |
|---|---|---|
| Logic | 2642 `SB_LUT4` + 479 `SB_CARRY` | 15252 gates (3767 `$_MUX_`) |
| Flip-flops | 906 | 2588 |
| Block RAM | 5 (register file 4, branch predictor 1) | - |
| DSP | 4 `SB_MAC16` (the multiplier's partial products) | - |

With no RAM or multipliers to map to, the generic flow has the register
file as 1024 flip-flops, the predictor as 512, and the multiplier as gates.
The flow fails on combinational loops, multiple or missing drivers, or a
latch.

`make synth-test` runs all 48 riscv-tests on Yosys's gate-level netlist
(behind `sim/netlist_wrapper.sv`) with cycle counts identical to the RTL.
Breaking one XOR gate in the netlist by hand fails every test.

## Place and route

`make pnr` places and routes the core with nextpnr on the iCE40 UP5K (the
iCEBreaker's chip) and the faster HX8K. The core's 408 I/O bits don't fit
any package, so `synth/pnr_harness.sv` feeds the inputs from a shift chain
and XOR-reduces registered outputs to one pin - measuring the core's own
register-to-register speed. Seed 1:

| | UP5K (`sg48`) | HX8K (`ct256`) |
|---|---|---|
| Fmax | 17.6 MHz | 40.5 MHz |
| Logic cells | 4560 / 5280 (86%) | 7216 / 7680 (94%) |
| Block RAM | 5 / 30 | 5 / 32 |
| DSP | 4 / 8 | none on the chip |

The critical path is EX: WB result, forwarding mux, ALU, EX/MEM. The UP5K
puts the multiplier on DSP blocks (`synth_ice40 -dsp`); the HX8K has none,
so it's synthesized separately with the multiplier in logic. Logic-cell
counts include ~350 flip-flops of harness. Fmax moves about ±5% with the
placer's seed, so the flow pins one (`PNR_SEED`); CI reports it but doesn't
gate on it.

### What each change did

Median Fmax over seeds 1-3 after each change (see
[architecture.md](architecture.md#changes-from-the-textbook)):

| Change | UP5K | HX8K | Logic cells | riscv-tests cycles |
|---|---|---|---|---|
| Starting point | 15.7 MHz | 40.8 MHz | 4708 | 14337 |
| Valid-bit flushes | 17.0 | 43.5 | 4716 | same |
| Forwarding precomputed in ID | 17.6 | 44.3 | 4819 | same |
| Register file in block RAM | 19.4 | 48.3 | 2175 | same |
| Redirect from MEM | 21.0 | 54.1 | 2185 | 14862 (+3.7%) |
| Memories addressed a cycle ahead | 18.9 | 49.1 | 2456 | same |
| Branch prediction at fetch | 18.3 | 46.8 | 2572 | 14774 |
| Per-branch counters | 18.1 | 47.4 | 2493 | same |
| M extension | 17.2 | 43.3 | 3395 (HX8K 6094) | same for RV32I |
| CSRs, traps, interrupts | 17.6 | 40.5 | 4560 (HX8K 7216) | same |

The first five fixed branch resolution, which had a forwarding compare, a
32-bit compare, the PC redirect and a 300-flop flush all in one cycle.
Addressing the memories a cycle ahead gave some speed back - the ALU result
now also addresses data memory - for memories that are real block RAM.
Branch prediction and the M extension trade a little Fmax for many fewer
cycles: +30% and 2.6x CoreMark/MHz respectively (see
[performance.md](performance.md)). Traps cost area more than speed: the
exceptions are decided in MEM, where the core already redirects, but their
first version made EX deeper - misaligned addresses checked on the ALU's
result, and a branch's misaligned target qualified by its compare - which
dropped the board below its clock until the address's low bits got an adder
of their own and the target check moved to MEM.

## Running on the iCEBreaker

`soc/soc.sv` wraps the core in a small SoC, and `board/icebreaker/` builds
it for the [iCEBreaker](https://github.com/icebreaker-fpga) (iCE40 UP5K),
clocked at 16.875 MHz by the PLL from the 12 MHz oscillator:

| Address | |
|---|---|
| `0x8000_0000` | instruction memory, 4 KB block RAM (the reset vector) |
| `0x8001_0000` | data memory, 4 KB block RAM (first 16 bytes unused, see below) |
| `0x4000_0000` | LEDs: LED1-5 (PMOD2), red, green |
| `0x4000_0004` | UART transmitter, 115200 8N1, over the USB serial port |
| `0x4000_0008` | timer: cycles since reset |
| `0x4000_000C` | the clock frequency |

The demo firmware (`soc/sw/`) greets over the UART and counts once a second
on the LEDs. It's baked into block RAM at synthesis.

```
make board-sim            # simulate the board build from RTL (~10 s)
make board                # bitstream: board/icebreaker/build/icebreaker.bin
make board-netlist-sim    # simulate the synthesized iCE40 netlist (~5 min)
```

Both simulations decode the UART and watch the LEDs:

```
Hello from Daedalus - RV32IM on an iCE40!
[  1.004 s] LED1-5 = 00001 ( 1)  red off  green on
[  2.004 s] LED1-5 = 00010 ( 2)  red off  green off

PASS: greeting received, LED count reached 2 at 1 s intervals
```

The PLL is simulated by `board/icebreaker/pll_model.sv` (Yosys's cell
library has it as an empty black box). The netlist sim uses Yosys's cell
models, with two workarounds in the Makefile: short generated names
(Verilator chokes on the longest flattened ones), and the models' default
input values off (Verilator would drive them onto nets - `BTN_N` held the
SoC in reset).

nextpnr derives the clock to meet from the PLL settings
(`icebreaker_top.sv`), so the build fails if timing doesn't close. Seed 1
makes 17.5 MHz with 4785 of 5280 logic cells (90%), 21 of 30 block RAMs and
4 of 8 DSPs; the critical path is the ALU result selecting a data-memory
bank. The CSRs and trap logic took the core from 62% of the chip to 90%:
the UP5K has little room left for more.

Two SoC changes got it there from 15.5 MHz: **peripherals decode a cycle
late** (a load right after a store still sees it), and **every store writes
DMEM**, so DMEM's write enable doesn't wait for the address decode - a
peripheral store also lands in DMEM's first 16 bytes, which
`soc/sw/link.ld` leaves unused. The clock was 17.25 MHz until the M
extension made placement tighter; 16.875 MHz had 5-9% margin on every seed
then, and seed 1 has 3.7% now.

To flash: `iceprog board/icebreaker/build/icebreaker.bin` (from WSL2,
attach the USB device with [usbipd-win](https://github.com/dorssel/usbipd-win)
first), then open the serial port at 115200 baud. CI uploads the bitstream
as the `icebreaker-bitstream` artifact. Not yet run on real hardware.
