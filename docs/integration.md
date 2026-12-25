# Integrating the core

`rtl/core/core.sv` is the core: the pipeline (`rtl/core/riscv.sv`), its
L1 caches (`rtl/cache/`) and two bus masters (`rtl/bus/`), ending at AXI4
for main memory, AXI4-Lite for the peripherals, interrupt wires and the
machine timer. One clock, `clk`; `rst` is synchronous, active high.
`soc/cached_soc.sv` is a complete example, `soc/chip.sv` a synthesizable
one. Build everything under `rtl/` except `top.sv` and `memory/ram.sv`
(simulation models).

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

`0x4000_0000`-`0x4FFF_FFFF` is I/O: uncached, through the AXI4-Lite port,
one access at a time, from MEM. Everything else is memory, through the
caches and the AXI4 port.

## Main memory: AXI4 master (`m_axi_*`)

64-bit data and addresses, ID 0, every output from a flip-flop.

- **Reads**: line fills, wrapping bursts of `LINE_BYTES / 8` beats, the
  wanted word first; `ARPROT[2]` set for instruction fills.
- **Writes**: line write-backs as incrementing bursts, every byte enabled;
  word writes (write-through) as single beats with byte enables.
- **One transaction at a time**: a write ends with its B response before
  anything else is sent. `RREADY` and `BREADY` are high whenever an answer
  is owed.
- **Fixed fields**: `AxSIZE` = 8 bytes, `ARBURST` = WRAP, `AWBURST` =
  INCR, `AxLOCK` = 0, `AxCACHE` = `0011`, `AxPROT[1:0]` = `01`.
- **Errors**: `RRESP` and `BRESP` aren't acted on yet - give OKAY.

The memory may hold `xREADY` low, pause between beats or answer late; the
core holds each `xVALID` and its payload until the handshake.

## Peripherals: AXI4-Lite master (`io_axil_*`)

One 64-bit access at a time, for a load or store to I/O in MEM; the
pipeline waits for the answer. Byte enables in `WSTRB`, the value copied to
every lane; `xPROT` = `001`. An error answer (`SLVERR`, `DECERR`) is a load
or store access fault, `mtval` the address. A store is sent exactly once.
`soc/io_axil.sv` puts this project's peripherals (`soc/soc_io.sv`) on it.

## Interrupts and the timer

| Port | |
|---|---|
| `irq_timer`, `irq_software`, `irq_external` | level-sensitive: held until the handler clears the cause (`mip.MTIP`, `MSIP`, `MEIP`) |
| `mtime` | 64 bits: the `time` CSR reads it |

The SoC keeps `mtime` and `mtimecmp` and drives `irq_timer` when
`mtime >= mtimecmp` (`soc/soc_io.sv`).

## Observation ports

`PCF`, `ALUResultM`, `WriteDataM`, `MemWriteM`, `byteEnable`, `RegWriteW`,
`RdW`, `ResultW`, `PCPlus4W`: for testbenches. Leave them open.

## Checking an integration

`sim/axi/axi4_check.sv` and `sim/axi/axil_check.sv` check both links in
simulation (build with `--assert`), as in `soc/cached_soc.sv`; `make
formal-axi` proves the masters keep those rules; `make cache-test` and the
benchmarks run on such a system.

## Not yet

More than one transaction at a time (non-blocking caches), acting on
errors to line fills and write-backs, exclusive accesses (the A
extension).
