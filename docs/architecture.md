# Architecture

![The whole SoC](images/soc.svg)

The SoC as built in SKY130 (`soc/chip.sv`): the core with its caches and
bus masters, the peripherals, the chip's pins, and main memory off the
chip. The figure is drawn by `docs/figures/soc.py`.

## The core

A classic 5-stage in-order pipeline from *Digital Design and Computer
Architecture: RISC-V Edition* (Harris & Harris), plus byte/halfword loads
and stores (`loadext`, per-byte `dmem` write enables), which the textbook
only really covers for words - and the changes below.

![The core's pipelined datapath](images/datapath.svg)

Every pipeline register, mux and unit is in the RTL under the same name
(`rtl/datapath.sv`, `rtl/control/`); black is data, blue is control. The
orange paths are what's most different from the textbook figure: they skip
a pipeline register because the cache at their end latches them itself.
The instruction cache is addressed with the PC the fetch register will
hold next (`IMemAddr`), and the data cache straight from EX (`DMemAddrE`)
- each a cycle ahead, so their arrays can be synchronous RAM. Likewise the
multiplier's partial products and the divider's result cross EX/MEM in the
units' own registers. Long feedback paths - the redirect to fetch, the
predictor update, forwarding, writeback - run around the outside. The
figure is drawn by `docs/figures/datapath.py`; rerun it after changing the RTL.

The hazard unit forwards from MEM and WB into EX and stalls a cycle when an
instruction uses a result MEM can't forward: a load's, or a multiply's,
divide's, `lui`'s, `jal`'s or `jalr`'s (MEM forwards only ALU results).

## Memory system

![The cached memory system](images/memory.svg)

The pipeline's two memory ports can stall (`IMemStall`, `DMemStall`).
Behind them are split L1 caches (`rtl/cache/`), and the core
(`rtl/core.sv`: the pipeline, its caches, and two bus masters) ends at two
standard interfaces - AXI4 for main memory, AXI4-Lite for the peripherals
([integration.md](integration.md)):

- **Instruction cache** (`icache.sv`): 4 KB of 16-byte lines, 4-way
  set-associative by default. A miss reads the line missed word first (a
  wrapping burst) and fetch goes on with each word as it arrives (early
  restart). A next-line prefetcher is there too, off: measured, it slows
  things down while the bus takes one transaction at a time.
- **Data cache** (`dcache.sv`): 4 KB, 2-way. Write-back by default:
  a miss that would evict a dirty line writes it back first. Or
  write-through, with stores queued in a write buffer. A miss freezes the
  pipeline.
- **Arbiter** (`mem_arbiter.sv`): one bus, one transaction at a time - data
  misses and write-backs first, then instruction fills, then write-through
  stores, then prefetches.
- **AXI4 master** (`rtl/bus/axi4_master.sv`): that bus as AXI4 - line
  fills as wrapping bursts, write-backs as incrementing ones, word writes
  as single beats, every output from a flip-flop (a cycle per request).
- **Main memory** (`sim/axi_mem.sv`): one array for code and data, one
  address map, as an AXI4 slave with a latency model, in simulation - the
  first word 10 cycles after the address by default, then one a cycle.
- **Peripherals** (`0x4xxx_xxxx`) bypass the data cache, through the I/O
  port (`rtl/bus/io_port.sv`), an AXI4-Lite master. It works from MEM,
  where nothing can cancel the instruction any more, so a store reaches a
  peripheral exactly once; the pipeline stalls until the answer. An error
  answer is an access fault.

Memory is one address space: code can be read as data and written as
data. `fence.i` makes such writes reach fetch: the data cache writes its
dirty lines back (or drains its write buffer), the instruction cache drops
its lines, and the pipeline fetches again what followed the `fence.i`.

A miss replaces the least recently used way (`cache_lru.sv`). Ways are a
parameter (1, 2 or 4): direct-mapped caches lost 4% of CoreMark at 4 KB,
mostly to data misses from lines competing for the same slot, which two
ways remove.

The caches read their arrays with the address the core gives a cycle
ahead, as the plain RAMs do, so the arrays can be SRAM - the orange paths
in the datapath figure feed them. Or the ports get one single-cycle,
dual-ported RAM and never stall (`rtl/memory/ram.sv`, in `soc/soc.sv`):
the core on its own. `make cache-test` and
`make coremark-cache` use the caches, `make test` and `make coremark` the
plain RAMs. CoreMark: 2.408 per MHz with the caches, 2.422 without
([performance.md](performance.md)). Sizes, policy and memory latency are
parameters; the details are in [rtl/cache/README.md](../rtl/cache/README.md), and
the figure is drawn by `docs/figures/memory.py`.

## Changes from the textbook

Mostly to get the clock up.

- **Forwarding selects are computed in ID** and registered into ID/EX, so
  the register-number compares are off EX's critical path. They're one-hot,
  over sources that all come straight from pipeline registers: the register
  file's read, MEM's ALU result, and WB's two results kept apart - MEM's
  own (load data, a multiply, divide or CSR read) and everything else
  (ALU result, PC+4, `lui`'s immediate), merged in MEM. So EX picks an
  operand with one AND-OR level, and WB's result mux, which the textbook
  puts at the head of the forwarding path, isn't on it.
- **The data address has its own adder** (rs1 + imm, `DMemAddrE`), so it
  skips the ALU's operand muxes and result select on its way to the memory.
- **Branches are predicted at fetch** (`rtl/common/branch_predict.sv`). The
  instruction memory is addressed a cycle ahead, so the instruction in IF is
  already there while the next fetch address is chosen: a `jal`, or a branch
  predicted taken, sends fetch straight to its target with no bubble.
  Branches follow a static rule (backward taken, forward not), corrected per
  branch by 128 2-bit counters in a synchronous-read table. The prediction
  travels with the instruction, and EX checks it.
- **Returns are predicted too**, from a 4-entry return-address stack in the
  same module: a call (`jal`/`jalr` writing `x1` or `x5`) pushes PC+4, a
  return (`jalr` through one of them, offset 0) pops it and fetch goes
  there. Each instruction carries the stack pointer it left behind; a
  redirect from MEM puts it back, which undoes what the wrong path pushed
  and popped. EX checks the target against `rs1`, so the stack's contents
  can never change results.
- **Mispredicts and `jalr` resolve in EX and redirect from MEM**, a cycle
  later, to the target or back to PC+4: 3 cycles, flushing IF, ID and EX.
- **Flushes clear as little as possible**: a valid bit in IF/ID, and only
  the control fields of a bubble in ID/EX and EX/MEM.
- **The register file is 31 registers of flip-flops**, read in ID with a
  write-first bypass from WB, and not reset (RISC-V allows x1-x31 to power
  up undefined). It used to read synchronously, a cycle early, so an FPGA
  could put it in block RAM; in SKY130 that only added 100 flip-flops and
  a second bypass level (about 5,000 µm²).
- **Memories are addressed a cycle ahead**, so they can be synchronous SRAM:
  instruction memory gets the next PC, and data memory is read and written
  from EX (`IMemAddr`, `DMemAddrE`, ...), so load data arrives in MEM as
  usual. A store written from EX can only still be cancelled by a redirect
  from MEM, which is already a register.
- **Either memory may take more than a cycle** (`IMemStall`, `DMemStall`;
  the protocol is at the top of `rtl/riscv.sv`), so a cache or slower
  memory can sit behind it. An instruction stall holds fetch and sends
  bubbles into decode, and the rest of the pipeline keeps going. A data
  stall freezes the whole pipeline: every pipeline register, the multiplier
  and the divider hold, so the access waiting in EX, and the load result
  due in MEM, wait together. With the stalls tied low, as in the SoC, the
  cycle counts are unchanged. The caches sit on these ports (see
  [Memory system](#memory-system)).
- **Multiply is pipelined over EX and MEM** (`rtl/common/multiplier.sv`):
  EX forms the partial products (shallow 16x16 multipliers) and the
  `mulh`/`mulhsu` sign correction; MEM adds them up. The result joins load
  data in MEM, so it takes the loads' path. At 64 bits EX takes two cycles
  ([64 bits](#64-bits)).
- **Divide is iterative** (`rtl/common/divider.sv`): one quotient bit per
  cycle on the operands' magnitudes, signs restored at the end. A divide
  holds EX for 66 cycles (34 for `divw` and the like) while fetch stalls and older instructions drain
  into MEM behind bubbles (`StallE`/`FlushM`); a redirect from an older
  mispredicted branch aborts it.

## 64 bits

The core is RV64IM: `XLEN`, a parameter of every module, is the width's
name, fixed at 64 (RV32 was dropped in Phase 8; it's at the `rv32-final`
tag). What 64 bits change from the textbook's 32:

- **The 32-bit forms** (`addw`, `slliw`, `divw`, ...) are one flag from
  decode (`WordD`) to the ALU, the multiplier and the divider: the operation
  is done on the low words and the result sign-extended.
- **Multiply takes a second cycle in EX**, so one every two cycles, and a
  stall like a divide's. EX forms sixteen 16x16 partial products from the
  operands; the second cycle reduces them and the
  sign correction to two 128-bit numbers with carry-save adders; MEM adds
  those. A single 64x64 multiply, or the sum of seventeen terms in MEM,
  would have set the clock.
- **Divide** stays a bit a cycle: 66 cycles in EX, 34 for the 32-bit forms,
  whose dividend starts in the top half.
- **Memory** is 64 bits wide: the data port, the caches' words (so lines of
  16 bytes or more), the AXI4 bus and the peripherals' AXI4-Lite port.
  Instructions stay 32 bits: the instruction cache picks the half. The
  peripherals' registers stay 32 bits, an access covering the pair it's in,
  so `mtime` and `mtimecmp` are read and written whole.
- **CSRs**: 64 bits wide, `misa` says RV64, `mcause`'s interrupt bit is bit
  63, and the upper-half CSRs (`mcycleh`, ..., `mstatush`) don't exist.
- **Addresses** are 64 bits in the pipeline, but memory is below 4 GB
  (`PABITS`, 32, in `rtl/core.sv`): the caches' tags keep 32 address bits,
  not 55 or 56 - a narrower compare on the chip's longest path, and smaller
  tag arrays. A fetch, load or store above 4 GB is refused (an access
  fault) rather than wrapping onto memory below.

## Traps and interrupts

Machine mode only, privileged spec 1.12 (`rtl/common/csr.sv`):

- **CSRs**: `mstatus`, `misa`, `mie`, `mip`, `mtvec` (direct or vectored),
  `mscratch`, `mepc`, `mcause`, `mtval`, the 64-bit `mcycle` and `minstret`,
  and read-only `cycle`, `time` and `instret` for user code (Zicntr; `time`
  is the SoC's `mtime`). The hardware performance counters read zero; the
  ID registers are zero. Any other CSR is illegal, PMP's included.
- **Exceptions**: illegal instruction, `ecall`, `ebreak`, misaligned
  loads, stores and jump targets, which trap rather than being split -
  software can emulate them in the handler - and load and store access
  faults: an I/O access the peripherals refuse (outside their map; on the
  bus, an AXI4-Lite error answer), or a cached one above memory. And
  instruction access faults: a fetch above memory, which the instruction
  cache refuses (`IMemFault`; the instruction becomes an all-zero word,
  illegal, so it does nothing on its way to MEM). `mtval` gets the address
  of a misaligned or refused access, of a misaligned target, or of a
  refused fetch.
- **Interrupts**: software, timer and external (`irq_software`,
  `irq_timer`, `irq_external`, level-sensitive), from the SoC: its machine
  timer (`mtime`, `mtimecmp`), an `msip` register, and the UART being ready
  to send (`soc/soc_io.sv`). `wfi` is a no-op, which the spec allows.

Everything is decided in MEM, where the core commits: what's older has
retired, and nothing younger has had a lasting effect - a store from EX is
the one thing that could, and it's held off. The instruction in MEM traps
if it raised an exception on the way: ID's illegal instruction (a CSR
access the core doesn't allow is one: `rtl/common/csr_check.sv`), `ecall`
or `ebreak`; EX's misaligned access, which then doesn't go to memory, or
misaligned target. It's replaced by a bubble, and `mepc` gets its PC. An
interrupt is taken after it instead: it commits, and `mepc` gets the PC it
would have gone on to.
Either way, or for an `mret` or a `fence.i`, MEM redirects fetch like a
mispredict (`RedirectM`) and everything younger is squashed. CSR instructions read
and write in MEM too, so their result comes from MEM, like a load's.

## Limitations

Machine mode only: no user or supervisor mode, so no memory protection
(PMP) or virtual memory, and no debug triggers. No compressed
instructions. An error answer to a cache line fill or write-back isn't
acted on yet: the simulation's protocol checkers flag it.
