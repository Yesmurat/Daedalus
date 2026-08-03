#!/usr/bin/env python3
"""Split a linked RV32I test ELF into $readmemh hex files for imem/dmem.

Usage: elf2hex.py <elf> <imem.hex> <dmem.hex> [dmem_origin_hex]

.text goes to imem.hex starting at word 0. .data/.sdata go to dmem.hex
prefixed with an `@<word-addr>` directive matching DMEM's origin - default
0x80002000, tests/env/link.ld's - so $readmemh drops them at the right
offset in the dmem RAM array. Pass dmem_origin_hex (e.g. 80008000) to
override for a different linker script, such as
tests/env/arch_test_link.ld's, which moves DMEM out from under IMEM's
larger budget.
"""
import struct
import subprocess
import sys
import tempfile
import os

OBJCOPY = "riscv64-unknown-elf-objcopy"
DEFAULT_DMEM_ORIGIN = 0x80002000  # must match tests/env/link.ld
DMEM_DEPTH_WORDS = 4096           # must match rtl/memory/data_mem.sv's DEPTH default


def dmem_word_base(dmem_origin):
    # rtl/memory/data_mem.sv only decodes the low bits of whatever address
    # it's given - a word index into its RAM array is dmem_origin modulo the
    # memory's own byte size, not dmem_origin itself. With dmem_origin far
    # above the array's size, skipping the modulo would silently place the
    # hex file's data at the wrong RAM index.
    return (dmem_origin % (DMEM_DEPTH_WORDS * 4)) // 4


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
    if len(sys.argv) not in (4, 5):
        print(f"usage: {sys.argv[0]} <elf> <imem.hex> <dmem.hex> [dmem_origin_hex]", file=sys.stderr)
        return 1

    elf, imem_hex, dmem_hex = sys.argv[1:4]
    dmem_origin = int(sys.argv[4], 16) if len(sys.argv) == 5 else DEFAULT_DMEM_ORIGIN

    text = extract_section(elf, ".text")
    data = extract_section(elf, ".data", ".sdata")

    with open(imem_hex, "w") as f:
        lines = to_hex_lines(text)
        f.write("\n".join(lines) + ("\n" if lines else ""))

    with open(dmem_hex, "w") as f:
        f.write(f"@{dmem_word_base(dmem_origin):x}\n")
        lines = to_hex_lines(data)
        f.write("\n".join(lines) + ("\n" if lines else ""))

    return 0


if __name__ == "__main__":
    sys.exit(main())
