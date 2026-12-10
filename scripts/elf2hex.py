#!/usr/bin/env python3
"""
Turn a linked RV32 or RV64 ELF into a $readmemh memory image.

Usage: elf2hex.py <elf> <hex> [base_hex]

Writes every loadable segment's bytes as 32-bit words, each run of them
after an `@<word index>` directive counted from the memory's base - default
0x80000000, where RAM starts in every system (rtl/memory/ram.sv,
sim/mainmem.sv) - so $readmemh puts code, constants and data at their
addresses in the one memory. .bss isn't written: the startup code zeroes it.
"""

import struct
import sys

DEFAULT_BASE = 0x80000000
PT_LOAD      = 1

def segments(elf):

	# The loadable segments' (address, bytes), from the program headers.

	data = open(elf, "rb").read()

	if data[:4] != b"\x7fELF" or data[4] not in (1, 2) or data[5] != 1:
		sys.exit(f"{elf}: not a little-endian ELF")

	# where e_phoff and e_phentsize are, and a program header's p_type,
	# p_offset, p_paddr and p_filesz
	if data[4] == 1:
		phoff,           = struct.unpack_from("<I", data, 28)
		phentsize, phnum = struct.unpack_from("<HH", data, 42)
		fields           = "<II4xII"

	else:
		phoff,           = struct.unpack_from("<Q", data, 32)
		phentsize, phnum = struct.unpack_from("<HH", data, 54)
		fields           = "<I4xQ8xQQ"

	out = []

	for i in range(phnum):
		p_type, p_offset, p_paddr, p_filesz = struct.unpack_from(fields, data, phoff + i * phentsize)

		if p_type == PT_LOAD and p_filesz:
			out.append((p_paddr, data[p_offset:p_offset + p_filesz]))

	return sorted(out)

def main():

	if len(sys.argv) not in (3, 4):
		print(f"usage: {sys.argv[0]} <elf> <hex> [base_hex]", file=sys.stderr)

		return 1

	elf, hex_path = sys.argv[1:3]
	base          = int(sys.argv[3], 16) if len(sys.argv) == 4 else DEFAULT_BASE
	lines         = []

	for addr, payload in segments(elf):

		if addr < base or addr % 4:
			sys.exit(f"{elf}: a segment at {addr:#x}, below the base {base:#x} or not word-aligned")

		payload += b"\x00" * (-len(payload) % 4)
		lines.append(f"@{(addr - base) // 4:x}")
		lines += [f"{w:08x}" for w, in struct.iter_unpack("<I", payload)]

	with open(hex_path, "w") as f:
		f.write("\n".join(lines) + "\n")

	return 0

if __name__ == "__main__":
	sys.exit(main())
