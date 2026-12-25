# Architecture

![The whole SoC](images/soc.svg)

The SoC as built in SKY130 (`soc/chip.sv`): the core with its caches and
bus masters, the peripherals, the chip's pins, and main memory off the
chip. Drawn by `docs/figures/soc.py`.

## The core

A classic 5-stage in-order pipeline from *Digital Design and Computer
Architecture: RISC-V Edition* (Harris & Harris), plus byte and halfword
loads and stores (`loadext`, per-byte write enables) and the changes below.

![The core's pipelined datapath](images/datapath.svg)

Every pipeline register, mux and unit is in the RTL under the same name
(`rtl/datapath.sv`, `rtl/control/`); black is data, blue is control. The
orange paths differ most from the textbook: they skip a pipeline register
because the cache at their end latches them itself. The instruction cache
gets the PC the fetch register will hold next (`IMemAddr`), the data cache
its address straight from EX (`DMemAddrE`) - each a cycle ahead, so the
arrays can be synchronous RAM. The multiplier's partial products and the
divider's result likewise cross EX/MEM in the units' own registers. Long
feedback paths - the redirect to fetch, the predictor update, forwarding,
writeback - run around the outside. Drawn by `docs/figures/datapath.py`;
rerun it after changing the RTL.

The hazard unit forwards from MEM and WB into EX, and stalls a cycle when
an instruction uses a result MEM can't forward: a load's, a multiply's,
divide's, `lui`'s, `jal`'s or `jalr`'s (MEM forwards only ALU results).

## Memory system

![The cached memory system](images/memory.svg)

The pipeline's two memory ports can stall (`IMemStall`, `DMemStall`).
Behind them are split L1 caches (`rtl/cache/`); the core (`rtl/core.sv`)
ends at AXI4 for main memory and AXI4-Lite for the peripherals
([integration.md](integration.md)):

- **Instruction cache** (`icache.sv`): 4 KB of 16-byte lines, 4-way by
  default. A miss reads the missed word first (a wrapping burst), and fetch
  goes on with each word as it arrives (early restart). A next-line
  prefetcher is there, off: it slows things down while the bus takes one
  transaction at a time.
- **Data cache** (`dcache.sv`): 4 KB, 2-way. Write-back by default, a
  dirty victim written back first; or write-through, stores queued in a
  write buffer. A miss freezes the pipeline.
- **Arbiter** (`mem_arbiter.sv`): one bus, one transaction at a time - data
  misses and write-backs first, then instruction fills, write-through
  stores, prefetches.
- **AXI4 master** (`rtl/bus/axi4_master.sv`): line fills as wrapping
  bursts, write-backs as incrementing ones, word writes as single beats,
  every output from a flip-flop (a cycle per request).
- **Main memory** (`sim/axi_mem.sv`, simulation only): one array for code
  and data, an AXI4 slave with a latency model - the first word 10 cycles
  after the address by default, then one a cycle.
- **Peripherals** (`0x4xxx_xxxx`) bypass the data cache through the I/O
  port (`rtl/bus/io_port.sv`), an AXI4-Lite master. It works from MEM,
  where nothing can cancel the instruction, so a store reaches a peripheral
  exactly once; the pipeline waits for the answer. An error answer is an
  access fault.

Memory is one address space, so code can be written as data. `fence.i`
makes such writes reach fetch: the data cache writes its dirty lines back
(or drains its write buffer), the instruction cache drops its lines, and
the pipeline fetches again what followed the `fence.i`.

A miss replaces the least recently used way (`cache_lru.sv`). Ways are a
parameter (1, 2 or 4): direct-mapped 4 KB caches lost 4% of CoreMark,
mostly to data lines competing for one slot, which two ways remove.

Without caches, each port gets one single-cycle, dual-ported RAM and never
stalls (`rtl/memory/ram.sv`, in `soc/soc.sv`): the core on its own. `make
cache-test` and `make coremark-cache` use the caches, `make test` and
`make coremark` the plain RAMs. CoreMark: 2.408 per MHz with the caches,
2.422 without ([performance.md](performance.md)). Sizes, policy and memory
latency are parameters; details in
[rtl/cache/README.md](../rtl/cache/README.md). Drawn by
`docs/figures/memory.py`.

## Changes from the textbook

Mostly to get the clock up.

- **Forwarding selects are computed in ID** and registered into ID/EX, so
  the register-number compares are off EX's critical path. They're one-hot,
  over sources that all come straight from pipeline registers: the register
  file, MEM's ALU result, and WB's two results kept apart - MEM's own (load
  data, a multiply, divide or CSR read) and the rest (ALU result, PC+4,
  `lui`'s immediate). EX picks an operand with one AND-OR level, and WB's
  result mux is off the forwarding path.
- **The data address has its own adder** (rs1 + imm, `DMemAddrE`), skipping
  the ALU's operand muxes and result select.
- **Branches are predicted at fetch** (`rtl/common/branch_predict.sv`).
  With the instruction memory addressed a cycle ahead, the instruction in
  IF is there while the next fetch address is chosen: a `jal`, or a branch
  predicted taken, goes straight to its target with no bubble. Branches
  follow a static rule (backward taken, forward not), corrected per branch
  by 128 2-bit counters in a synchronous-read table. The prediction
  travels with the instruction, and EX checks it.
- **Returns are predicted** from a 4-entry return-address stack in the same
  module: a call (`jal`/`jalr` writing `x1` or `x5`) pushes PC+4, a return
  (`jalr` through one of them, offset 0) pops it. Each instruction carries
  the stack pointer it left behind, and a redirect from MEM puts it back,
  undoing the wrong path's pushes and pops. EX checks the target against
  `rs1`, so the stack can never change results.
- **Mispredicts and `jalr` resolve in EX and redirect from MEM**, a cycle
  later: 3 cycles, flushing IF, ID and EX.
- **Flushes clear as little as possible**: a valid bit in IF/ID, and only
  the control fields of a bubble in ID/EX and EX/MEM.
- **The register file is 31 registers of flip-flops**, read in ID with a
  write-first bypass from WB, not reset (RISC-V allows x1-x31 to power up
  undefined).
- **Memories are addressed a cycle ahead**, so they can be synchronous
  SRAM, and load data still arrives in MEM. A store written from EX can
  only be cancelled by a redirect from MEM, which is already a register.
- **Either memory may take more than a cycle** (the protocol is at the top
  of `rtl/riscv.sv`). An instruction stall holds fetch and sends bubbles
  into decode while the rest goes on. A data stall freezes everything -
  every pipeline register, the multiplier and the divider - so the access
  in EX and the load result due in MEM wait together. With the stalls tied
  low the cycle counts are unchanged.
- **Multiply is pipelined** (`rtl/common/multiplier.sv`): EX forms the
  partial products and the `mulh`/`mulhsu` sign correction, MEM adds them
  up, so the result takes the loads' path ([64 bits](#64-bits)).
- **Divide is iterative** (`rtl/common/divider.sv`): one quotient bit a
  cycle on the operands' magnitudes, signs restored at the end. It holds EX
  while fetch stalls and older instructions drain into MEM behind bubbles
  (`StallE`/`FlushM`); a redirect from an older mispredicted branch aborts
  it.

## 64 bits

The core is RV64IM. `XLEN`, a parameter of every module, is fixed at 64
(the last RV32 core is at the `rv32-final` tag). What 64 bits change:

- **The 32-bit forms** (`addw`, `slliw`, `divw`, ...) are one flag from
  decode (`WordD`) to the ALU, multiplier and divider: the operation runs
  on the low words and the result is sign-extended.
- **Multiply takes a second cycle in EX**, so one every two cycles, with a
  stall like a divide's. EX forms sixteen 16x16 partial products; the
  second cycle reduces them and the sign correction to two 128-bit numbers
  with carry-save adders; MEM adds those. A single 64x64 multiply, or a sum
  of seventeen terms in MEM, would have set the clock.
- **Divide** takes 66 cycles in EX, 34 for the 32-bit forms, whose
  dividend starts in the top half.
- **Memory** is 64 bits wide: the data port, the caches' words (so lines of
  16 bytes or more), the AXI4 bus and the AXI4-Lite port. Instructions stay
  32 bits; the instruction cache picks the half. The peripherals' registers
  stay 32 bits, an access covering the pair it's in, so `mtime` and
  `mtimecmp` are read and written whole.
- **CSRs** are 64 bits, `misa` says RV64, `mcause`'s interrupt bit is 63,
  and the upper-half CSRs (`mcycleh`, ..., `mstatush`) don't exist.
- **Addresses** are 64 bits in the pipeline, but memory is below 4 GB
  (`PABITS`, 32, in `rtl/core.sv`): the tags keep 32 address bits, not 55
  or 56 - a narrower compare on the chip's longest path and smaller tag
  arrays. A fetch, load or store above 4 GB is an access fault rather than
  wrapping onto memory below.

## Traps and interrupts

Machine mode only, privileged spec 1.12 (`rtl/common/csr.sv`):

- **CSRs**: `mstatus`, `misa`, `mie`, `mip`, `mtvec` (direct or vectored),
  `mscratch`, `mepc`, `mcause`, `mtval`, the 64-bit `mcycle` and `minstret`,
  and read-only `cycle`, `time` (the SoC's `mtime`) and `instret` (Zicntr).
  The performance counters and ID registers read zero. Any other CSR is
  illegal, PMP's included.
- **Exceptions**: illegal instruction, `ecall`, `ebreak`; misaligned loads,
  stores and jump targets, which trap rather than being split (a handler
  can emulate them); load and store access faults - an I/O access the
  peripherals refuse (an AXI4-Lite error answer) or a cached one above
  memory; instruction access faults - a fetch above memory, which the
  instruction cache refuses (`IMemFault`; the instruction becomes an
  all-zero word, illegal, which does nothing on its way to MEM). `mtval`
  gets the address of a misaligned or refused access or target.
- **Interrupts**: software, timer and external (`irq_software`,
  `irq_timer`, `irq_external`, level-sensitive), from the SoC's machine
  timer (`mtime`, `mtimecmp`), its `msip` register and the UART being ready
  to send (`soc/soc_io.sv`). `wfi` is a no-op, which the spec allows.

Everything is decided in MEM, where the core commits: what's older has
retired, and nothing younger has had a lasting effect - a store from EX
could, and it's held off. The instruction in MEM traps if it raised an
exception on the way: ID's illegal instruction (including a CSR access the
core doesn't allow: `rtl/common/csr_check.sv`), `ecall` or `ebreak`, or
EX's misaligned access (which then doesn't go to memory) or target. It
becomes a bubble and `mepc` gets its PC. An interrupt is taken after it
instead: it commits, and `mepc` gets the PC it would have gone on to.
Either way, and for `mret` or `fence.i`, MEM redirects fetch like a
mispredict (`RedirectM`), squashing everything younger. CSR instructions
also read and write in MEM, so their result comes from MEM, like a load's.

## Limitations

Machine mode only: no user or supervisor mode, so no memory protection
(PMP) or virtual memory, and no debug triggers. No compressed
instructions. An error answer to a line fill or write-back isn't acted on
yet: the simulation's protocol checkers flag it.
