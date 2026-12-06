# Architecture

A classic 5-stage in-order pipeline from *Digital Design and Computer
Architecture: RISC-V Edition* (Harris & Harris), plus byte/halfword loads
and stores (`loadext`, per-byte `dmem` write enables), which the textbook
only really covers for words - and the changes below.

![The core's pipelined datapath](datapath.svg)

Every pipeline register, mux and unit is in the RTL under the same name
(`rtl/datapath.sv`, `rtl/control/`); black is data, blue is control. The
orange paths are what's most different from the textbook figure: they skip
a pipeline register because the block at their end latches them itself.
The instruction memory is addressed with the PC the fetch register will
hold next (`IMemAddr`), the register file with the instruction still on the
fetch bus, and the data memory straight from EX (`DMemAddrE`) - each a
cycle ahead, so all three can be synchronous RAM (SRAM macros, or a
cache's arrays). Likewise the multiplier's partial products and the
divider's result cross EX/MEM in the units' own registers. Long feedback paths - the redirect to fetch, the
predictor update, forwarding, writeback - run around the outside. The
figure is drawn by `docs/datapath.py`; rerun it after changing the RTL.

The hazard unit forwards from MEM and WB into EX and stalls a cycle when an
instruction uses a result MEM can't forward: a load's, or a multiply's,
divide's, `lui`'s, `jal`'s or `jalr`'s (MEM forwards only ALU results).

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
  branch by 256 2-bit counters in a synchronous-read table. The prediction
  travels with the instruction, and EX checks it.
- **Mispredicts and `jalr` resolve in EX and redirect from MEM**, a cycle
  later, to the target or back to PC+4: 3 cycles, flushing IF, ID and EX.
- **Flushes clear as little as possible**: a valid bit in IF/ID, and only
  the control fields of a bubble in ID/EX and EX/MEM.
- **The register file reads synchronously**, so it can be a RAM macro (the
  SKY130 flow builds it from flip-flops for now). It's addressed from the
  instruction on the fetch bus a cycle early, with two levels of write
  bypass, and isn't reset (RISC-V allows x1-x31 to power up undefined).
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
  cycle counts are unchanged. `cache/` puts instruction and data caches on
  these ports, over a slow main memory ([cache/README.md](../cache/README.md);
  what they cost, [performance.md](performance.md#with-caches)).
- **Multiply is pipelined over EX and MEM** (`rtl/common/multiplier.sv`):
  EX forms four 16x16 partial products (shallow multipliers) and the
  `mulh`/`mulhsu` sign correction; MEM adds
  them up. The result joins load data in MEM, so it takes the loads' path.
  One multiply can start every cycle.
- **Divide is iterative** (`rtl/common/divider.sv`): one quotient bit per
  cycle on the operands' magnitudes, signs restored at the end. A divide
  holds EX for 34 cycles while fetch stalls and older instructions drain
  into MEM behind bubbles (`StallE`/`FlushM`); a redirect from an older
  mispredicted branch aborts it.

## Traps and interrupts

Machine mode only, privileged spec 1.12 (`rtl/common/csr.sv`):

- **CSRs**: `mstatus`, `misa`, `mie`, `mip`, `mtvec` (direct or vectored),
  `mscratch`, `mepc`, `mcause`, `mtval`, the 64-bit `mcycle` and `minstret`,
  and read-only `cycle`, `time` and `instret` for user code (Zicntr; `time`
  is the SoC's `mtime`). The hardware performance counters read zero; the
  ID registers are zero. Any other CSR is illegal, PMP's included.
- **Exceptions**: illegal instruction, `ecall`, `ebreak`, and misaligned
  loads, stores and jump targets, which trap rather than being split -
  software can emulate them in the handler. `mtval` gets the address of a
  misaligned access or target.
- **Interrupts**: software, timer and external (`irq_software`,
  `irq_timer`, `irq_external`, level-sensitive), from the SoC: its machine
  timer (`mtime`, `mtimecmp`), an `msip` register, and the UART being ready
  to send (`soc/soc_io.sv`). `wfi` is a no-op, which the spec allows.

Everything is decided in MEM, where the core commits: what's older has
retired, and nothing younger has had a lasting effect - a store from EX is
the one thing that could, and it's held off. The instruction in MEM traps
if it raised an exception on the way (ID's illegal instruction, `ecall` or
`ebreak`; EX's misaligned access, which then doesn't go to memory, or
misaligned target) or is a CSR access the core doesn't allow; it's
replaced by a bubble, and `mepc` gets its PC. An interrupt is taken after
it instead: it commits, and `mepc` gets the PC it would have gone on to.
Either way, or for an `mret`, MEM redirects fetch like a mispredict
(`RedirectM`) and everything younger is squashed. CSR instructions read
and write in MEM too, so their result comes from MEM, like a load's.

## Limitations

Machine mode only: no user or supervisor mode, so no memory protection
(PMP) or virtual memory, and no debug triggers. No compressed
instructions, and no `fence.i`: instruction and data memories are separate,
so code can't be written at run time.
