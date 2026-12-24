"""
Moves the li1-met1 vias on cell pins that the router leaves too close to
the cell's other li1: it can put a via's pad 5 nm past the pin's edge,
0.165 um from the next shape in the cell, where li.3 wants 0.17, and it
doesn't see it (seen on the flops' D and the tristate buffers' TE_B). Each
such via moves the least it can, keeping its centre on the pin, with a met1
piece from its old place.

	fix_vias.py <cells.lef> <in.def> <out.def>
"""

import re
import sys

PAD   = 0.085  # the via's li1 pad: a 0.17 um square
SPACE = 0.17   # li.3
ROW_H = 2.72
STEP  = 0.01   # DEF units
REACH = 30     # steps tried each way

def read_lef(path):

	"""
	Each cell's li1: its pins' rectangles by pin, and the rest (OBS)
	"""

	cells = {}
	cell  = None
	pin   = None
	layer = None

	for line in open(path):

		w = line.split()

		if not w:
			continue

		if w[0] == "MACRO":
			cell = cells.setdefault(w[1], {"pins": {}, "obs": []})

		elif w[0] == "PIN" and cell is not None:
			pin = w[1]

		elif w[0] == "OBS":
			pin = None

		elif w[0] == "LAYER":
			layer = w[1]

		elif w[0] == "RECT" and cell is not None and layer == "li1":

			r = tuple(float(v) for v in w[1:5])

			if pin is None:
				cell["obs"].append(r)

			else:
				cell["pins"].setdefault(pin, []).append(r)

		elif w[0] == "END" and len(w) > 1 and pin == w[1]:
			pin = None

	return cells

def place(r, x, y, orient):

	if orient == "N":
		return (x + r[0], y + r[1], x + r[2], y + r[3])

	if orient == "FS":
		return (x + r[0], y + ROW_H - r[3], x + r[2], y + ROW_H - r[1])

	sys.exit("fix_vias: a cell in orientation " + orient)

def gap(a, b):

	dx = max(b[0] - a[2], a[0] - b[2], 0)
	dy = max(b[1] - a[3], a[1] - b[3], 0)

	return (dx * dx + dy * dy) ** 0.5

def inside(px, py, r):
	return r[0] <= px <= r[2] and r[1] <= py <= r[3]

def clear(px, py, others):

	pad = (px - PAD, py - PAD, px + PAD, py + PAD)

	for r in others:

		g = gap(pad, r)

		if 0 < g < SPACE - 1e-6:
			return False

	return True

def main():

	cells = read_lef(sys.argv[1])
	text  = open(sys.argv[2]).read()
	units = int(re.search(r"UNITS DISTANCE MICRONS (\d+)", text).group(1))

	if units != 100:
		sys.exit("fix_vias: DEF units %d, not 100" % units)

	rows = {}

	for m, x, y, orient in re.findall(r"- \S+ (\S+)\s+\+ (?:PLACED|FIXED) \( (\d+) (\d+) \) (\S+)", text):

		if m in cells and cells[m]["pins"]:
			rows.setdefault(int(y), []).append((int(x), m, orient))

	moved = 0
	stuck = []

	def fix(m):

		nonlocal moved
		lead, X, Y = m.group(1), int(m.group(2)), int(m.group(3))
		px, py     = X * STEP, Y * STEP
		y0         = int(Y // (ROW_H / STEP) * (ROW_H / STEP))

		for x0, master, orient in rows.get(y0, ()):

			if not x0 <= X <= x0 + 1000:
				continue

			cx, cy = x0 * STEP, y0 * STEP
			pins   = {p: [place(r, cx, cy, orient) for r in rs] for p, rs in cells[master]["pins"].items()}
			mine   = [p for p, rs in pins.items() if any(inside(px, py, r) for r in rs)]

			if len(mine) != 1:
				continue

			others = [place(r, cx, cy, orient) for r in cells[master]["obs"]]
			others += [r for p, rs in pins.items() if p != mine[0] for r in rs]

			if clear(px, py, others):
				return m.group(0)

			for d in range(1, REACH + 1):

				for dx, dy in ((d, 0), (-d, 0), (0, d), (0, -d)):

					nx, ny = (X + dx) * STEP, (Y + dy) * STEP

					if any(inside(nx, ny, r) for r in pins[mine[0]]) and clear(nx, ny, others):
						moved += 1
						tail = "( %d * )" % (X + dx) if dy == 0 else "( * %d )" % (Y + dy)

						return "%sli1 ( %d %d ) L1M1_PR_MR\n      NEW met1 ( %d %d ) %s" % (lead, X + dx, Y + dy, X, Y, tail)

			stuck.append((master, px, py))

			return m.group(0)

		return m.group(0)

	start = text.index("\nNETS ")
	end   = text.index("\nEND NETS")
	nets  = re.sub(r"((?:NEW|ROUTED) )li1 \( (\d+) (\d+) \) L1M1_PR_MR", fix, text[start:end])
	open(sys.argv[3], "w").write(text[:start] + nets + text[end:])
	print("fix_vias: moved %d vias" % moved)

	for s in stuck:
		print("fix_vias: can't move the via on %s at (%.2f, %.2f)" % s)

	if stuck:
		sys.exit(1)

main()
