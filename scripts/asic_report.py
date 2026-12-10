#!/usr/bin/env python3
"""
Summarize an OpenROAD-flow-scripts run, of the pipeline or the chip
(asic/Makefile).

Usage: asic_report.py <ORFS WORK_HOME> <flow variant> <clock period, ns>
                      [<design nickname>]

Prints a box: timing at the target clock, area, power, and
the DRC/LVS results if they've been run.
"""

import json
import os
import sys

work, variant, period = sys.argv[1], sys.argv[2], float(sys.argv[3])
nickname              = sys.argv[4] if len(sys.argv) > 4 else "daedalus"
sub                   = os.path.join("sky130hd", nickname, variant)
logs                  = os.path.join(work, "logs", sub)
reports               = os.path.join(work, "reports", sub)
results               = os.path.join(work, "results", sub)

with open(os.path.join(logs, "6_report.json")) as f:
	m = json.load(f)

def metric(name):
	return m.get("finish__" + name)

setup, hold = metric("timing__setup__ws"), metric("timing__hold__ws")
fmax        = 1000.0 / (period - setup) if setup is not None else None

def drc():

	path = os.path.join(reports, "6_drc_count.rpt")

	if not os.path.exists(path):
		return "not run (make drc)"

	n = int(open(path).read().strip() or 0)

	return "clean" if n == 0 else f"{n} violations"

def lvs():

	path = os.path.join(logs, "6_lvs.log")

	if not os.path.exists(path):
		return "not run (make lvs)"

	text = open(path).read()

	if "Netlists match" in text:
		return "netlists match"

	return "MISMATCH" if "don't match" in text else "unknown (see 6_lvs.log)"

rows = [
	("Clock target", f"{period:g} ns ({1000 / period:.1f} MHz)"),
	("Timing", f"setup slack {setup:+.2f} ns, hold slack {hold:+.2f} ns"
	 + ("" if setup >= 0 and hold >= 0 else "  - NOT MET")),
	("Fmax", f"{fmax:.1f} MHz" if fmax else "?"),
	("Cells", f"{metric('design__instance__count__stdcell')} standard cells, "
	 f"{metric('design__instance__count__class:sequential_cell')} flip-flops"),
	("Cell area", f"{metric('design__instance__area__stdcell'):,.0f} um^2 "
	 f"in {metric('design__core__area'):,.0f} um^2 of core "
	 f"({100 * metric('design__instance__utilization'):.0f}%)"),
	("Power", f"{1000 * metric('power__total'):.1f} mW (default activity)"),
	("DRC", drc()),
	("LVS", lvs()),
]

title = "SKY130 (sky130hd), OpenROAD-flow-scripts"
lines = [title, ""] + [f"{k + ':':<15} {v}" for k, v in rows]
width = max(len(line) for line in lines) + 6

print("=" * width)

for line in lines:
	print(f"=  {line:<{width - 6}}  =")

print("=" * width)
print(f"GDS: {os.path.join(results, '6_final.gds')}")
