# SIMD-lite accelerator

A packed-arithmetic extension operating on the existing 32-bit GPRs, split
into either four 8-bit lanes (`.b`) or two 16-bit lanes (`.h`). All
instructions use the standard R-type layout under RISC-V's reserved
custom-0 opcode:

```
31          25 24   20 19   15 14  12 11   7 6      0
[  funct7    ][ rs2  ][ rs1  ][funct3][ rd  ][opcode ]
     7           5       5       3      5       7
```

- **opcode** = `0001011` (custom-0) for every instruction below
- **funct3** selects lane width: `000` = byte (4 lanes), `001` = halfword (2 lanes)
- **funct7** selects the operation

## Instructions

| Mnemonic | opcode | funct3 | funct7 | Description |
|---|---|---|---|---|
| `padd.b rd, rs1, rs2`   | `0001011` | `000` | `0000000` | 4 packed byte adds, wrapping (overflow discarded, no carry into next lane) |
| `padd.h rd, rs1, rs2`   | `0001011` | `001` | `0000000` | 2 packed halfword adds, wrapping |
| `psub.b rd, rs1, rs2`   | `0001011` | `000` | `0000001` | 4 packed byte subtracts, wrapping (underflow discarded, no borrow from next lane) |
| `psub.h rd, rs1, rs2`   | `0001011` | `001` | `0000001` | 2 packed halfword subtracts, wrapping |
| `paddu.b rd, rs1, rs2`  | `0001011` | `000` | `0000010` | 4 packed byte adds, saturating unsigned (clamps at `0xFF` instead of wrapping) |
| `psubu.b rd, rs1, rs2`  | `0001011` | `000` | `0000011` | 4 packed byte subtracts, saturating unsigned (clamps at `0x00` instead of wrapping) |
| `pmin.b rd, rs1, rs2`   | `0001011` | `000` | `0000100` | 4 packed byte unsigned minimums, per lane |
| `pmax.b rd, rs1, rs2`   | `0001011` | `000` | `0000101` | 4 packed byte unsigned maximums, per lane |
| `pcmpeq.b rd, rs1, rs2` | `0001011` | `000` | `0000110` | 4 packed byte equality tests, per lane - `0xFF` if `rs1` lane == `rs2` lane, else `0x00` |

`padd`/`psub` get both width variants since wrapping arithmetic is
signedness-agnostic (same reason plain RV32I `add` has no `addu`). The rest
are byte-only for now - halfword saturating/min/max/cmpeq can be added
later without touching this encoding, since `funct7`'s upper bits are still
unused.
