#!/usr/bin/env python3
"""Golden-model comparison: diff the RTL's retirement trace against Spike's.

Usage: spike_diff.py <elf> <rtl_trace>

Runs `spike` on the same ELF the RTL trace came from, filters both down to
"a register was written" events (PC, rd, value) - which is what
sim/sim_main.cpp's SIM_TRACE output already is - and compares them in
retirement order. Spike's own boot stub (which always runs first, at
addresses below the program's actual 0x80000000 link base - see
tests/env/link.ld) and any non-register-writing instruction in its log are
filtered out to match.

Exits 0 and prints "MATCH (n instructions)" if the two traces agree exactly
over the RTL trace's length, or 1 with the first mismatching instruction
otherwise.
"""
import os
import re
import subprocess
import sys

SPIKE = os.environ.get("SPIKE_BIN", "spike")
SPIKE_ISA = "rv32im_zicsr_zicntr"
SPIKE_MEM = "0x80000000:0x4000"  # must cover tests/env/link.ld's IMEM+DMEM span
PROGRAM_BASE = 0x80000000        # spike's own boot stub lives below this

# e.g. "core   0: 3 0x80000004 (0x00200193) x3  0x00000002"
COMMIT_RE = re.compile(
    r"core\s+\d+:\s+\d+\s+(0x[0-9a-f]+)\s+\((0x[0-9a-f]+)\)\s+x(\d+)\s+(0x[0-9a-f]+)"
)

# CSRs whose values the two may rightly differ on: implementation IDs
# (Spike has its own marchid), and counters, which depend on timing. A
# register written by reading one is left out of the comparison, both sides.
UNCOMPARED_CSRS = {0xF11, 0xF12, 0xF13,                  # mvendorid, marchid, mimpid
                   0xB00, 0xB80, 0xB02, 0xB82,           # mcycle(h), minstret(h)
                   0xC00, 0xC80, 0xC01, 0xC81, 0xC02, 0xC82}  # cycle, time, instret


def reads_uncompared_csr(insn):
    return (insn & 0x7f) == 0x73 and (insn >> 12) & 3 != 0 and (insn >> 20) in UNCOMPARED_CSRS


def run_spike(elf, instructions):
    cmd = [SPIKE, f"--isa={SPIKE_ISA}", "--priv=m", "--pmpregions=0", f"-m{SPIKE_MEM}", "--log-commits",
           f"--instructions={instructions}", elf]
    result = subprocess.run(cmd, capture_output=True, text=True)
    return result.stdout + result.stderr


def parse_spike_log(log_text):
    """Spike's register writes, and the PCs of instructions that read a CSR
    in UNCOMPARED_CSRS."""
    commits, skip_pcs = [], set()
    for line in log_text.splitlines():
        m = COMMIT_RE.search(line)
        if not m:
            continue
        pc = int(m.group(1), 16)
        insn = int(m.group(2), 16)
        rd = int(m.group(3))
        value = int(m.group(4), 16)
        if pc < PROGRAM_BASE or rd == 0:
            continue
        if reads_uncompared_csr(insn):
            skip_pcs.add(pc)
            continue
        commits.append((pc, rd, value))
    return commits, skip_pcs


def parse_rtl_trace(path):
    commits = []
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            pc_s, rd_s, value_s = line.split()
            commits.append((int(pc_s, 16), int(rd_s, 16), int(value_s, 16)))
    return commits


def main():
    if len(sys.argv) != 3:
        print(f"usage: {sys.argv[0]} <elf> <rtl_trace>", file=sys.stderr)
        return 1

    elf, rtl_trace_path = sys.argv[1:3]

    rtl_commits = parse_rtl_trace(rtl_trace_path)
    # Give spike enough headroom to cover the RTL trace plus its own boot
    # stub, with margin for instructions that don't write a register. Spike
    # runs in batches of 5000 steps, and a trap ends a batch early - and the
    # run, if it's the last batch - so allow plenty: the tests end in a
    # tight loop, which spike runs through quickly.
    spike_log = run_spike(elf, instructions=max(len(rtl_commits) * 4 + 1000, 1000000))
    spike_commits, skip_pcs = parse_spike_log(spike_log)
    rtl_commits = [c for c in rtl_commits if c[0] not in skip_pcs]

    if len(spike_commits) < len(rtl_commits):
        print(f"MISMATCH: spike only retired {len(spike_commits)} register writes, "
              f"RTL trace has {len(rtl_commits)}", file=sys.stderr)
        return 1

    for i, (rtl_c, spike_c) in enumerate(zip(rtl_commits, spike_commits)):
        if rtl_c != spike_c:
            rtl_pc, rtl_rd, rtl_val = rtl_c
            spike_pc, spike_rd, spike_val = spike_c
            print(f"MISMATCH at instruction {i}:", file=sys.stderr)
            print(f"  RTL:   pc={rtl_pc:08x} x{rtl_rd}={rtl_val:08x}", file=sys.stderr)
            print(f"  spike: pc={spike_pc:08x} x{spike_rd}={spike_val:08x}", file=sys.stderr)
            return 1

    print(f"MATCH ({len(rtl_commits)} instructions)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
