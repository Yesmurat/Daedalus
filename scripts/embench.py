#!/usr/bin/env python3
"""
Embench-IoT 1.0 on the simulated SoC (`make -C bench embench`).

Usage: embench.py <simulator> [plusargs...]

Runs each of its programs (embench/ in the simulator's build directory,
bench/build or build64, built with CPU_MHZ=1 by bench/Makefile) on it, in parallel, and reads the cycles each
spent in benchmark() from its PASS line. Embench's score, as its own
scripts compute it (vendor/embench-iot/pylib/embench_core.py): each
program's speed relative to the reference platform (an Arm Cortex-M4,
vendor/embench-iot/baseline-data/speed.json, in ms), where at 1 MHz a
program's time in ms is its cycles / 1000; then their geometric mean - the
score per MHz - and geometric standard deviation.

Exits 1 unless every program passed.
"""

import json
import math
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

BENCH   = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bench")
EMBENCH = os.path.join(BENCH, "..", "vendor", "embench-iot")
PASS_RE = re.compile(r"^PASS: (\S+): (\d+) cycles$", re.M)

def run(sim, prog, args):

	# the simulator is <build>/<configuration>/Vbench_top
	build = os.path.join(os.path.dirname(os.path.dirname(sim)), "embench")
	cmd   = [sim, f"+MEM={build}/{prog}.hex", "+MAX_SECONDS=10"] + args
	out = subprocess.run(cmd, cwd=BENCH, capture_output=True, text=True).stdout
	m   = PASS_RE.search(out)

	if not m or m.group(1) != prog:
		return prog, None, out

	return prog, int(m.group(2)), out

def main():

	if len(sys.argv) < 2:
		print(f"usage: {sys.argv[0]} <simulator> [plusargs...]", file=sys.stderr)

		return 1

	sim, args = os.path.abspath(sys.argv[1]), sys.argv[2:]

	with open(os.path.join(EMBENCH, "baseline-data", "speed.json")) as f:
		ref = json.load(f)

	progs = sorted(ref)

	with ThreadPoolExecutor(os.cpu_count()) as pool:
		results = list(pool.map(lambda p: run(sim, p, args), progs))

	failed = [(p, out) for p, n, out in results if n is None]

	for p, out in failed:
		print(f"FAIL: {p}\n{out[-1500:]}")

	if failed:
		return 1

	cycles = {p: n for p, n, _ in results}
	rel    = {p: ref[p] / (cycles[p] / 1000) for p in progs}
	mean   = math.exp(sum(math.log(r) for r in rel.values()) / len(rel))
	sd     = math.exp(math.sqrt(sum(math.log(r / mean) ** 2 for r in rel.values()) / len(rel)))

	print("| Program | Cycles | Relative speed |")
	print("|---|---:|---:|")

	for p in progs:
		print(f"| {p} | {cycles[p]:,} | {rel[p]:.2f} |")

	print(f"\nPASS: Embench-IoT 1.0, {len(progs)} programs: {mean:.2f} per MHz "
	      f"(geometric SD {sd:.2f}, range {mean / sd:.2f}-{mean * sd:.2f})")

	return 0

if __name__ == "__main__":
	sys.exit(main())
