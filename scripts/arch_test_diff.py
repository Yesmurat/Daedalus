#!/usr/bin/env python3
"""
Golden-model comparison for riscv-arch-test: diff the RTL's dumped
[begin_signature, end_signature) region against Spike's own.

Usage: arch_test_diff.py <elf> <dut_signature>

Runs `spike --isa=rv32im +signature=<tmp> +signature-granularity=4` on the
same ELF sim/sim_main.cpp's SIM_SIG dump came from (see
tests/env/model_test.h and tests/env/arch_test_link.ld), then compares the
two signature files word by word. Both are already in the same format - one
32-bit hex word per line, no "0x" prefix - since sim_main.cpp's arch-test
mode writes it out to match Spike's `--signature-granularity=4` exactly.

Exits 0 and prints "MATCH (n words)" if the files agree exactly, or 1 with
the first mismatching word otherwise.
"""

import os
import subprocess
import sys
import tempfile

SPIKE     = os.environ.get("SPIKE_BIN", "spike")
SPIKE_ISA = "rv{}im"  # the width, from the ELF
SPIKE_MEM = "0x80000000:0x10000"  # must cover tests/env/arch_test_link.ld's IMEM+DMEM span

# arch-test programs don't use HTIF tohost/fromhost (see tests/env/model_test.h),
# so Spike never sees an exit condition on its own - cap it generously instead.

INSTRUCTION_LIMIT = 200000

def xlen(elf):

	# the ELF's class byte: 1 for 32 bits, 2 for 64
	with open(elf, "rb") as f:
		return 64 if f.read(5)[4] == 2 else 32

def run_spike(elf):

	with tempfile.NamedTemporaryFile(suffix=".sig") as tmp:

		cmd = [SPIKE, f"--isa={SPIKE_ISA.format(xlen(elf))}", f"-m{SPIKE_MEM}",
		       f"--instructions={INSTRUCTION_LIMIT}",
		       f"+signature={tmp.name}", "+signature-granularity=4", elf]

		subprocess.run(cmd, capture_output=True, text=True)

		with open(tmp.name) as f:
			return [line.strip() for line in f if line.strip()]

def read_signature(path):

	with open(path) as f:
		return [line.strip() for line in f if line.strip()]

def main():

	if len(sys.argv) != 3:
		print(f"usage: {sys.argv[0]} <elf> <dut_signature>", file=sys.stderr)

		return 1

	elf, dut_sig_path = sys.argv[1:3]

	dut_sig   = read_signature(dut_sig_path)
	spike_sig = run_spike(elf)

	if len(spike_sig) != len(dut_sig):
		print(f"MISMATCH: spike produced {len(spike_sig)} signature words, "
		      f"DUT produced {len(dut_sig)}", file=sys.stderr)

		return 1

	for i, (dut_w, spike_w) in enumerate(zip(dut_sig, spike_sig)):

		if dut_w != spike_w:
			print(f"MISMATCH at word {i}: DUT={dut_w} spike={spike_w}", file=sys.stderr)

			return 1

	print(f"MATCH ({len(dut_sig)} words)")

	return 0

if __name__ == "__main__":
	sys.exit(main())
