#!/usr/bin/env python3
"""CoreMark against cache size and memory latency (`make -C bench sweep`).

Builds the cached SoC's simulator once per cache size (bench/Makefile's
`cached` configuration, instruction and data caches the same size), runs
CoreMark on each at every memory latency, in parallel, and prints a table of
CoreMark/MHz - the SoC's score with single-cycle memory and no caches,
for reference.

    cache_sweep.py [--sizes 1024,2048,...] [--latencies 1,5,...] [--line 16]
                   [--iways 4] [--dways 2] [--ways N] [--write-through [--wb 4]]
                   [--write <cycles>] [--jobs N]

The instruction cache has --iways ways, the data cache --dways (1, 2 or 4;
defaults 4 and 2, as the SoC's); --ways sets both. The data cache is
write-back unless --write-through (with a --wb-entry
write buffer). --write sets the cycles a write keeps the memory busy, past
its words (the memory's +MEMWRITE); by default as long as a read's latency.
"""
import argparse
import os
import re
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor

BENCH = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "bench")


def ints(s):
    return [int(x) for x in s.split(",") if x]


def build(size, line, wb, wback, iways, dways):
    sim = f"build/sim_cache_{size}_{size}_{line}_{wb}_{wback}_{iways}_{dways}/Vbench_top"
    subprocess.run(["make", "-s", "-C", BENCH, sim, f"ICACHE={size}", f"DCACHE={size}",
                    f"LINE={line}", f"WB={wb}", f"WBACK={wback}", f"IWAYS={iways}", f"DWAYS={dways}"],
                   check=True)
    return sim


CM_ARGS = ["+IMEM=build/coremark.imem.hex", "+DMEM=build/coremark.dmem.hex"]


def run(sim, args):
    out = subprocess.run([os.path.join(BENCH, sim)] + CM_ARGS + args, cwd=BENCH,
                         capture_output=True, text=True).stdout
    m = re.search(r"CoreMark/MHz: ([\d.]+)", out)
    if not m or "PASS:" not in out:
        sys.exit(f"{sim} {' '.join(args)}: no valid CoreMark result\n{out[-2000:]}")
    return float(m.group(1)), out


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--sizes", type=ints, default=ints("1024,2048,4096,8192,16384"))
    ap.add_argument("--latencies", type=ints, default=ints("1,5,10,20"))
    ap.add_argument("--line", type=int, default=16)
    ap.add_argument("--iways", type=int, default=4)
    ap.add_argument("--dways", type=int, default=2)
    ap.add_argument("--ways", type=int)
    ap.add_argument("--wb", type=int, default=4)
    ap.add_argument("--write-through", action="store_true")
    ap.add_argument("--write", type=int, default=0)
    ap.add_argument("--jobs", type=int, default=os.cpu_count())
    a = ap.parse_args()
    if a.ways:
        a.iways = a.dways = a.ways

    subprocess.run(["make", "-s", "-C", BENCH, "build/sim/Vbench_top", "build/coremark.imem.hex"], check=True)
    with ThreadPoolExecutor(a.jobs) as pool:
        wback = 0 if a.write_through else 1
        sims = dict(zip(a.sizes, pool.map(lambda s: build(s, a.line, a.wb, wback, a.iways, a.dways), a.sizes)))
        base = pool.submit(run, "build/sim/Vbench_top", [])
        jobs = {(s, l): pool.submit(run, sims[s], [f"+MEMLAT={l}"] + ([f"+MEMWRITE={a.write}"] if a.write else []))
                for s in a.sizes for l in a.latencies}
        results = {k: f.result()[0] for k, f in jobs.items()}
        base_score = base.result()[0]

    write = f"{a.write} cycle(s)" if a.write else "as long as a read"
    policy = f"write-through, {a.wb}-entry write buffer" if a.write_through else "write-back"
    def way(n):
        return "direct-mapped" if n == 1 else f"{n}-way"
    assoc = f"{way(a.iways)} instruction cache, {way(a.dways)} data cache"
    print(f"CoreMark/MHz: {assoc}, {a.line}-byte lines, {policy}, a write keeps memory busy {write}")
    print(f"(single-cycle memory, no caches: {base_score:.3f})\n")
    print("| Caches (each) | " + " | ".join(f"latency {l}" for l in a.latencies) + " |")
    print("|---|" + "---|" * len(a.latencies))
    for s in a.sizes:
        name = f"{s // 1024} KB" if s >= 1024 else f"{s} B"
        print(f"| {name} | " + " | ".join(f"{results[(s, l)]:.3f}" for l in a.latencies) + " |")


if __name__ == "__main__":
    main()
