# Architecture

![The whole SoC](images/soc.svg)

The SoC as built in SKY130 (`soc/chip.sv`): the core with its caches and
bus masters, the peripherals, the chip's pins, and main memory off the
chip. Drawn by `docs/figures/soc.py`.

## The core

A classic 5-stage in-order pipeline from *Digital Design and Computer
Architecture: RISC-V Edition* (Harris & Harris), plus byte and halfword
loads and stores (`loadext`, per-byte write enables).

![The core's pipelined datapath](images/datapath.svg)

Every pipeline register, mux and unit is in the RTL under the same name
(`rtl/core/datapath.sv`, `rtl/control/`); black is data, blue is control. The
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

- **Branch prediction at fetch** (`rtl/common/branch_predictor.sv`): the
  instruction in IF is decoded as the next fetch address is chosen, so a
  `jal` or a branch predicted taken goes to its target with no bubble.
  Branches are predicted backward taken, forward not, corrected by 128
  2-bit counters (`counter_table.sv`); EX checks, and a mispredict costs
  3 cycles.
- **Return-address stack** (`rtl/common/ras.sv`): 4 entries. A call
  (`jal`/`jalr` writing `x1` or `x5`) pushes PC+4, a return pops it. A
  redirect restores the stack pointer each instruction carries, undoing
  the wrong path.
- **Multiply over two cycles**: EX forms sixteen 16x16 partial products,
  its second cycle reduces them to two 128-bit numbers, MEM adds those - a
  64x64 multiply in one cycle would set the clock.
- **Memory below 4 GB** (`PABITS` = 32): the cache tags keep 32 address
  bits instead of 55-56, a narrower compare on the chip's slowest path; an
  access above 4 GB is an access fault.

## Memory system

![The cached memory system](images/memory.svg)

The pipeline's two memory ports can stall (`IMemStall`, `DMemStall`).
Behind them are split L1 caches (`rtl/cache/`); the core (`rtl/core/core.sv`)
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
- **Main memory** (`sim/axi/axi_mem.sv`, simulation only): one array for code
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
