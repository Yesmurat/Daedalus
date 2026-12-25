# Integrating the core

`rtl/core.sv` is the core: the pipeline (`rtl/riscv.sv` and below), its
L1 caches (`rtl/cache/`) and two bus masters (`rtl/bus/`). It ends at
standard interfaces - AXI4 for main memory, AXI4-Lite for the peripherals -
plus interrupt wires and the machine timer. One clock, `clk`; `rst` is
synchronous and active high. `soc/cached_soc.sv` is a complete example, and
`soc/chip.sv` a synthesizable one: the core and its peripherals, with the
AXI4 port on pins and a synchronizer for an asynchronous reset.

Everything under `rtl/` except `top.sv` and `memory/ram.sv` (simulation
models for the core alone) goes into a build.

## Parameters

| Parameter | Default | |
|---|---|---|
| `XLEN` | 64 | the data and address width: 64 only (RV64IM) |
| `RESET_VECTOR` | `0x8000_0000` | the first instruction fetched |
| `ICACHE_BYTES`, `DCACHE_BYTES` | 4096 | a power of two, at least two sets |
| `LINE_BYTES` | 16 | 16 or 32: a burst of 2 or 4 beats |
| `ICACHE_WAYS`, `DCACHE_WAYS` | 4, 2 | 1, 2 or 4 |
| `WRITE_BACK` | 1 | the data cache's policy; 0 for write-through |
| `WB_DEPTH` | 4 | write-through's write buffer, in words |

## Address map

The core decides one thing by address: `0x4000_0000`-`0x4FFF_FFFF` is
I/O - uncached, through the AXI4-Lite port, one access at a time, from
MEM. Everything else is memory, through the caches and the AXI4 port.
(A table of memory regions will replace this, with Linux support.)

## Main memory: AXI4 master (`m_axi_*`)

64-bit data, 64-bit addresses, 1-bit IDs (always 0). Every output comes
from a flip-flop: a request goes out the cycle after the caches hand it over.

- **Reads**: line fills - wrapping bursts of `LINE_BYTES / 8` beats, the
  word wanted first. `ARPROT[2]` is set for the instruction cache's.
- **Writes**: line write-backs (write-back data cache) - incrementing
  bursts, line-aligned, every byte enabled - and word writes
  (write-through), single beats with their byte enables.
- **One transaction at a time.** A write ends with its B response before
  anything else is sent, so the memory needn't order a read after a
  write. `RREADY` and `BREADY` are high whenever an answer is owed.
- **Fixed fields**: `AxSIZE` = 8 bytes, `ARBURST` = WRAP, `AWBURST` = INCR, `AxLOCK` = 0,
  `AxCACHE` = `0011`, `AxPROT[1:0]` = `01` (privileged, secure).
- **Errors**: `RRESP` and `BRESP` aren't acted on yet - give OKAY.

The memory may take its time anywhere: hold `xREADY` low, pause between
read beats, answer late. The core holds each `xVALID`, with what it
carries, until the handshake.

## Peripherals: AXI4-Lite master (`io_axil_*`)

One access at a time, 64 bits wide, for a load or store to I/O while it's
in MEM: the pipeline waits for the answer. Byte enables in `WSTRB`, the stored value
copied to every lane they could pick. `xPROT` = `001`. An error answer
(`SLVERR`, `DECERR`) traps: a load or store access fault, `mtval` the
address. A store is sent exactly once - only from MEM, where nothing can
cancel the instruction any more.

`soc/io_axil.sv` puts this project's peripherals (`soc/soc_io.sv`) on it:
LEDs, a UART, the machine timer, `msip`; DECERR outside
`0x4000_0000`-`0x4002_FFFF`.

## Interrupts and the timer

| Port | |
|---|---|
| `irq_timer`, `irq_software`, `irq_external` | level-sensitive: held until the handler clears the cause (`mip.MTIP`, `MSIP`, `MEIP`) |
| `mtime` | 64 bits: the `time` CSR reads it |

The SoC keeps `mtime` and `mtimecmp` (the privileged spec's machine timer)
and drives `irq_timer` when `mtime >= mtimecmp`; `soc/soc_io.sv` does,
registering the compare.

## Observation ports

`PCF`, `ALUResultM`, `WriteDataM`, `MemWriteM`, `byteEnable`, `RegWriteW`,
`RdW`, `ResultW`, `PCPlus4W`: the pipeline's signals, for testbenches.
Leave them open.

## Checking an integration

- `sim/axi4_check.sv` and `sim/axil_check.sv` watch the two links in
  simulation (build with `--assert`): each channel's VALID rules, burst
  lengths and LAST, responses only when owed, the core's one transaction
  at a time. `soc/cached_soc.sv` shows them in place.
- `make formal-axi` proves both masters keep those rules, and send what
  they were given, for every input sequence and any number of cycles.
- The test programs (`make cache-test`) and benchmarks run on a
  system like the one above; `tests/irq/io_fault.S` checks access faults.

## Not yet

More than one transaction at a time (non-blocking caches: Phase 10),
acting on errors to line fills and write-backs (Phase 13), exclusive
accesses (the A extension: Phase 13).
