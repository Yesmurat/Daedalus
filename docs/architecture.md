# Architecture

A classic 5-stage in-order pipeline from *Digital Design and Computer
Architecture: RISC-V Edition* (Harris & Harris), plus byte/halfword loads
and stores (`loadext`, per-byte `dmem` write enables), which the textbook
only really covers for words - and the changes below.

```mermaid
flowchart LR
    IF["IF\nfetch + branch prediction\n+ regfile read address"] --> ID["ID\ndecode + regfile data"]
    ID --> EX["EX\nALU / branch resolve / multiply, divide"]
    EX --> MEM["MEM\ndata memory + PC redirect\n+ multiply/divide result"]
    MEM --> WB["WB\nregister writeback"]
    WB -.forward.-> EX
    MEM -.forward.-> EX
    MEM -.redirect + flush on mispredict / jalr.-> IF
```

The hazard unit forwards from MEM and WB into EX and stalls a cycle when an
instruction uses a result MEM can't forward: a load's, or a multiply's,
divide's, `lui`'s, `jal`'s or `jalr`'s (MEM forwards only ALU results).

## Changes from the textbook

Mostly to get the clock up - each measured, see
[fpga.md](fpga.md#what-each-change-did).

- **Forwarding selects are computed in ID** and registered into ID/EX, so
  the register-number compares are off EX's critical path.
- **Branches are predicted at fetch** (`rtl/common/branch_predict.sv`). The
  instruction memory is addressed a cycle ahead, so the instruction in IF is
  already there while the next fetch address is chosen: a `jal`, or a branch
  predicted taken, sends fetch straight to its target with no bubble.
  Branches follow a static rule (backward taken, forward not), corrected per
  branch by 256 2-bit counters in block RAM. The prediction travels with the
  instruction, and EX checks it.
- **Mispredicts and `jalr` resolve in EX and redirect from MEM**, a cycle
  later, to the target or back to PC+4: 3 cycles, flushing IF, ID and EX.
- **Flushes clear as little as possible**: a valid bit in IF/ID, and only
  the control fields of a bubble in ID/EX and EX/MEM.
- **The register file reads synchronously**, so it maps to block RAM. It's
  addressed from the instruction on the fetch bus a cycle early, with two
  levels of write bypass, and isn't reset (RISC-V allows x1-x31 to power up
  undefined).
- **Memories are addressed a cycle ahead**, so they can be block RAM:
  instruction memory gets the next PC, and data memory is read and written
  from EX (`IMemAddr`, `DMemAddrE`, ...), so load data arrives in MEM as
  usual. A store written from EX can only still be cancelled by a redirect
  from MEM, which is already a register.
- **Multiply is pipelined over EX and MEM** (`rtl/common/multiplier.sv`):
  EX forms four 16x16 partial products (shallow multipliers in an ASIC, DSP
  blocks on an iCE40) and the `mulh`/`mulhsu` sign correction; MEM adds
  them up. The result joins load data in MEM, so it takes the loads' path.
  One multiply can start every cycle.
- **Divide is iterative** (`rtl/common/divider.sv`): one quotient bit per
  cycle on the operands' magnitudes, signs restored at the end. A divide
  holds EX for 34 cycles while fetch stalls and older instructions drain
  into MEM behind bubbles (`StallE`/`FlushM`); a redirect from an older
  mispredicted branch aborts it.

## Limitations

No CSRs, traps or interrupts, and no misaligned loads, stores or jump
targets (RISC-V allows leaving them out; formal verification assumes
software doesn't use them - see
[verification.md](verification.md#formal-verification)).
