#!/usr/bin/env python3
"""Summarize nextpnr-ice40 `--report` JSON files as plain text.

Usage: pnr_report.py <device>:<package>=<report.json> [...]

For each device prints the achieved Fmax, logic-cell utilization, and the
length of the register-to-register critical path (split into logic and
routing delay), boxed in `=`. The path's full cell-by-cell breakdown is in
the matching nextpnr log. synth/Makefile writes the result to
synth/build/pnr.stat (and CI copies it into the job summary).
"""
import json
import sys


def summarize(device, package, path):
    with open(path) as f:
        report = json.load(f)

    rows = []

    # One clock in the harness (clk); nextpnr names it after its global buffer.
    for clock in report["fmax"].values():
        rows.append(("Fmax", f"{clock['achieved']:.2f} MHz"))

    lc = report["utilization"]["ICESTORM_LC"]
    rows.append(("Logic cells", f"{lc['used']} / {lc['available']} "
                                f"({100 * lc['used'] / lc['available']:.0f}%)"))

    # critical_paths also holds the I/O-pin paths of the harness itself
    # (<async> endpoints); only the clocked one is the core's.
    for cp in report["critical_paths"]:
        if "<async>" in (cp["from"], cp["to"]):
            continue
        delay = {}
        for step in cp["path"]:
            delay[step["type"]] = delay.get(step["type"], 0.0) + step["delay"]
        total = sum(delay.values())
        routing = delay.get("routing", 0.0)
        rows.append(("Critical path", f"{total:.1f} ns "
                                      f"({total - routing:.1f} ns logic, {routing:.1f} ns routing)"))

    label_w = max(len(label) for label, _ in rows) + 1  # +1 for the colon
    lines = [f"iCE40 {device.upper()} ({package})", ""]
    lines += [f"{label + ':':<{label_w}}  {value}" for label, value in rows]
    return lines


def box(lines, width):
    edge = "=" * (width + 6)
    body = [f"=  {line:<{width}}  =" for line in lines]
    return "\n".join([edge, *body, edge])


def main():
    if len(sys.argv) < 2:
        print(f"usage: {sys.argv[0]} <device>:<package>=<report.json> ...", file=sys.stderr)
        return 1

    sections = []
    for arg in sys.argv[1:]:
        name, _, path = arg.partition("=")
        device, _, package = name.partition(":")
        sections.append(summarize(device, package, path))

    # Every box the same width, so they line up.
    width = max(len(line) for lines in sections for line in lines)
    print("\n\n".join(box(lines, width) for lines in sections))
    return 0


if __name__ == "__main__":
    sys.exit(main())
