#!/usr/bin/env python3
"""Summarize nextpnr-ice40 `--report` JSON files as plain text.

Usage: pnr_report.py <device>=<report.json> [<device>=<report.json> ...]

For each device prints the achieved Fmax, logic-cell utilization, and the
register-to-register critical path: where it starts and ends, and how its
delay splits between logic and routing. synth/Makefile writes the result to
synth/build/pnr.stat (and CI copies it into the job summary).
"""
import json
import sys


def summarize(device, path):
    with open(path) as f:
        report = json.load(f)

    lines = [f"=== {device} ==="]

    # One clock in the harness (clk); nextpnr names it after its global buffer.
    for clock in report["fmax"].values():
        lines.append(f"Fmax:        {clock['achieved']:6.2f} MHz")

    util = report["utilization"]
    lc = util["ICESTORM_LC"]
    lines.append(f"Logic cells: {lc['used']} / {lc['available']} "
                 f"({100 * lc['used'] / lc['available']:.0f}%)")

    # critical_paths also holds the I/O-pin paths of the harness itself
    # (<async> endpoints); only the clocked one is the core's.
    for cp in report["critical_paths"]:
        if "<async>" in (cp["from"], cp["to"]):
            continue
        steps = cp["path"]
        delay = {}
        for step in steps:
            delay[step["type"]] = delay.get(step["type"], 0.0) + step["delay"]
        total = sum(delay.values())
        routing = delay.get("routing", 0.0)
        lines.append(f"Critical path: {total:.1f} ns "
                     f"({total - routing:.1f} ns logic, {routing:.1f} ns routing)")
        lines.append(f"  from {steps[0]['to']['cell']}")
        lines.append(f"  to   {steps[-1]['to']['cell']}")

    return "\n".join(lines)


def main():
    if len(sys.argv) < 2:
        print(f"usage: {sys.argv[0]} <device>=<report.json> ...", file=sys.stderr)
        return 1

    blocks = []
    for arg in sys.argv[1:]:
        device, _, path = arg.partition("=")
        blocks.append(summarize(device, path))
    print("\n\n".join(blocks))
    return 0


if __name__ == "__main__":
    sys.exit(main())
