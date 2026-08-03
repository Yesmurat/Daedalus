#!/usr/bin/env python3
"""Split a linked RV32I test ELF into $readmemh hex files for imem/dmem.

Usage: elf2hex.py <elf> <imem.hex> <dmem.hex>

.text goes to imem.hex starting at word 0. .data/.sdata go to dmem.hex
prefixed with an `@<word-addr>` directive matching DMEM's origin in
tests/env/link.ld, so $readmemh drops them at the right offset in the
dmem RAM array.
"""
import struct
import subprocess
import sys
import tempfile
import os

OBJCOPY = "riscv64-unknown-elf-objcopy"
DMEM_ORIGIN = 0x80002000  # must match tests/env/link.ld
DMEM_DEPTH_WORDS = 4096   # must match rtl/dmem.sv's DEPTH default

# rtl/dmem.sv only decodes the low bits of whatever address it's given (see
# tests/env/link.ld) - a word index into its RAM array is DMEM_ORIGIN modulo
# the memory's own byte size, not DMEM_ORIGIN itself. With DMEM_ORIGIN far
# above the array's size (0x80002000 vs. a 16KB array here), skipping the
# modulo would silently place the hex file's data at the wrong RAM index.
DMEM_WORD_BASE = (DMEM_ORIGIN % (DMEM_DEPTH_WORDS * 4)) // 4


def extract_section(elf, *sections):
    with tempfile.NamedTemporaryFile(delete=False) as tmp:
        tmp_path = tmp.name
    try:
        cmd = [OBJCOPY, "-O", "binary"]
        cmd += [f"--only-section={s}" for s in sections]
        cmd += [elf, tmp_path]
        result = subprocess.run(cmd, capture_output=True, text=True)
        if result.returncode != 0:
            return b""
        with open(tmp_path, "rb") as f:
            return f.read()
    finally:
        os.unlink(tmp_path)


def to_hex_lines(data):
    if len(data) % 4:
        data = data + b"\x00" * (4 - len(data) % 4)
    return [f"{struct.unpack_from('<I', data, i)[0]:08x}" for i in range(0, len(data), 4)]


def main():
    if len(sys.argv) != 4:
        print(f"usage: {sys.argv[0]} <elf> <imem.hex> <dmem.hex>", file=sys.stderr)
        return 1

    elf, imem_hex, dmem_hex = sys.argv[1:4]

    text = extract_section(elf, ".text")
    data = extract_section(elf, ".data", ".sdata")

    with open(imem_hex, "w") as f:
        lines = to_hex_lines(text)
        f.write("\n".join(lines) + ("\n" if lines else ""))

    with open(dmem_hex, "w") as f:
        f.write(f"@{DMEM_WORD_BASE:x}\n")
        lines = to_hex_lines(data)
        f.write("\n".join(lines) + ("\n" if lines else ""))

    return 0


if __name__ == "__main__":
    sys.exit(main())
