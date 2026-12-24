#!/usr/bin/env python3
"""
Draws docs/soc.svg: the whole SoC as built in SKY130 (soc/chip.sv) - the
core (rtl/core.sv) with its caches and bus masters, the peripherals
(soc/io_axil.sv, soc/soc_io.sv), the chip's pins, and main memory off it.

    python3 docs/soc.py      # rewrites docs/soc.svg
"""
import math
import os

W, H  = 1700, 1330
BG    = "#121314"
FRAME = "#3d3e42"
GREY  = "#5f6063"
PANEL = "#3a3b3f"
BOX   = "#27282c"
EDGE  = "#45464b"
TEAL  = "#00809d"
WHITE = "#ffffff"
SOFT  = "#c4c6cc"
FONT  = "Open Sans, Segoe UI, Helvetica, Arial, sans-serif"

out = []


def emit(s):
	out.append(s)


def esc(s):
	return s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")


def text(x, y, s, size=18, color=WHITE, anchor="middle", weight="bold", rotate=False):

	turn = f' transform="rotate(-90 {x} {y})"' if rotate else ""

	emit(f'<text x="{x}" y="{y}" font-size="{size}" fill="{color}" text-anchor="{anchor}" '
	     f'font-weight="{weight}" dominant-baseline="middle"{turn}>{esc(s)}</text>')


def rect(x, y, w, h, fill, stroke=None):

	line = f' stroke="{stroke}" stroke-width="1.5"' if stroke else ""

	emit(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{fill}"{line}/>')


def box(x, y, w, h, title, sub=None, size=18):
	"""
	A dark block: a bold title, and under it a smaller line or two
	"""
	rect(x, y, w, h, BOX, EDGE)

	lines = sub.split("\n") if sub else []
	top   = y + h / 2 - 11 * len(lines)

	text(x + w / 2, top, title, size)

	for i, l in enumerate(lines):
		text(x + w / 2, top + 24 + 20 * i, l, 14, SOFT, weight="normal")


def head(tip, back):
	"""
	An arrowhead at tip, pointing away from back; returns where the line
	should stop, at the head's base
	"""
	dx, dy = tip[0] - back[0], tip[1] - back[1]
	n      = math.hypot(dx, dy)
	ux, uy = dx / n, dy / n
	bx, by = tip[0] - 12 * ux, tip[1] - 12 * uy
	pts    = [tip, (bx - 6 * uy, by + 6 * ux), (bx + 6 * uy, by - 6 * ux)]

	emit(f'<polygon points="{" ".join(f"{x:.1f},{y:.1f}" for x, y in pts)}" fill="{TEAL}"/>')

	return (bx, by)


def path(pts, both=False):
	"""
	A teal line through pts, with a head at the end (and the start if both);
	heads are polygons, as not every SVG viewer draws markers
	"""
	pts     = list(pts)
	pts[-1] = head(pts[-1], pts[-2])

	if both:
		pts[0] = head(pts[0], pts[1])

	d = "M " + " L ".join(f"{x:.1f},{y:.1f}" for x, y in pts)

	emit(f'<path d="{d}" fill="none" stroke="{TEAL}" stroke-width="2.5"/>')


def arrow(x1, y1, x2, y2, both=True):
	path([(x1, y1), (x2, y2)], both)


emit(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" '
     f'font-family="{FONT}">')
rect(0, 0, W, H, BG)

# Main memory, off the chip, and the chip's outline
box(1110, 24, 460, 84, "Main memory (off chip)", "AXI4 slave, from 0x8000_0000")
rect(150, 160, 1500, 1140, "none", FRAME)
rect(560, 140, 580, 40, BG)
text(850, 160, "Daedalus SoC: RV64IM, SKY130", 30)

# The pins
PX, PW = 190, 70
rect(PX, 230, PW, 780, TEAL)
text(PX + PW / 2, 620, "Chip pins", 22, rotate=True)

pins = [(430, "uart_tx", False), (530, "leds[7:0]", False), (860, "rst_n", True), (930, "clk", True)]

for y, name, into in pins:
	if into:
		arrow(30, y, PX - 6, y, both=False)
	else:
		arrow(PX - 6, y, 30, y, both=False)

	text(30, y - 16, name, 15, SOFT, anchor="start", weight="normal")

# The peripherals: AXI4-Lite registers in banks 64 KB apart
QX, QW = 330, 300
periph = [
	(395, "UART transmitter", "115,200 baud; send a byte, read busy"),
	(495, "LEDs", "8 outputs"),
	(595, "Machine timer", "mtime, mtimecmp"),
	(695, "Interrupt registers", "MSIP; IRQ_EN: UART ready"),
]

for y, title, sub in periph:
	box(QX, y, QW, 72, title, sub)
	arrow(QX + QW + 8, y + 36, 712, y + 36)

arrow(QX - 8, 431, PX + PW + 6, 431, both=False)
arrow(QX - 8, 531, PX + PW + 6, 531, both=False)

box(QX, 830, QW, 72, "Reset synchronizer", "asserts at once, releases on a clock edge")
arrow(PX + PW + 6, 860, QX - 8, 860, both=False)

# The peripheral bus
rect(720, 360, 64, 650, GREY)
text(752, 685, "Peripherals: AXI4-Lite slave, 0x4000_0000-0x4002_FFFF", 18, rotate=True)

# The core, inside the bus to main memory
CX, CY, CW, CH = 840, 330, 770, 680
rect(CX, 250, CW, 60, GREY)
text(CX + CW / 2, 280, "AXI4 master: 64-bit, line bursts, registered outputs", 20)
arrow(1340, 112, 1340, 244)

rect(CX, CY, CW, CH, GREY)
text(CX + CW / 2, CY + CH - 34, "RV64IM core: five-stage in-order pipeline", 22)

box(CX + 24, CY + 20, 90, CH - 90, "", None)
text(CX + 69, CY + 20 + (CH - 90) / 2, "AXI4-Lite master: uncached I/O", 17, rotate=True)
arrow(790, 685, CX + 18, 685)

IX = CX + 136
IW = CX + CW - 24 - IX


def row(y, h, cells, gap=14):
	"""
	Boxes side by side across the core's inside, equal widths
	"""
	w = (IW - gap * (len(cells) - 1)) / len(cells)

	for i, (title, sub) in enumerate(cells):
		box(IX + i * (w + gap), y, w, h, title, sub)

	return w


row(CY + 20, 64, [("Memory arbiter", "one bus request at a time")])

for x in (IX + IW * 0.25, IX + IW * 0.75):
	arrow(x, 314, x, CY + 16)

cw = row(CY + 124, 84, [
	("Instruction cache", "1 KB, 4-way, 16-byte lines\nearly restart"),
	("Data cache", "1 KB, 2-way, 16-byte lines\nwrite-back"),
])

for x in (IX + cw / 2, IX + cw + 14 + cw / 2):
	arrow(x, CY + 88, x, CY + 120)

sw = row(CY + 248, 84, [
	("IF", "fetch\npredict"),
	("ID", "decode\nregisters"),
	("EX", "ALU, branches\nmul, div"),
	("MEM", "data cache\nCSRs, traps"),
	("WB", "write back"),
], gap=10)

arrow(IX + sw / 2, CY + 212, IX + sw / 2, CY + 244)
arrow(IX + 3 * (sw + 10) + sw / 2, CY + 212, IX + 3 * (sw + 10) + sw / 2, CY + 244)

row(CY + 364, 84, [
	("Branch predictor", "128 two-bit counters\n4-entry return stack"),
	("Register file", "31 x 64 bits\nwrite-first bypass"),
	("Hazard unit", "forwarding, stalls\nflushes"),
])
row(CY + 472, 84, [
	("Multiplier", "2 cycles in EX\n1 in MEM"),
	("Divider", "a bit a cycle\n66 cycles (34 for W)"),
	("CSRs and traps", "machine mode\ninterrupts"),
])

# Interrupts and the timer, from the peripherals to the CSRs
iw = (IW - 28) / 3
ix = IX + 2 * (iw + 14) + iw / 2

path([(QX + QW / 2, 767), (QX + QW / 2, 790), (680, 790), (680, 1040), (ix, 1040), (ix, CY + 560)])
text(1000, 1062, "interrupts (timer, software, external) and mtime", 16, SOFT, weight="normal")

# The two builds
rect(230, 1100, 1340, 170, PANEL)
text(900, 1130, "Two builds of the same SoC, sky130_fd_sc_hd cells", 20)
rect(260, 1160, 630, 84, TEAL)
text(575, 1188, "Caches built from flip-flops", 19)
text(575, 1218, "9.0 ns (111 MHz), 0.48 ns to spare, 1.456 mm²", 16, weight="normal")
rect(910, 1160, 630, 84, TEAL)
text(1225, 1188, "Caches built from RAM macros (12)", 19)
text(1225, 1218, "8.5 ns (117.6 MHz), 0.06 ns to spare, 1.306 mm² with the macros", 16, weight="normal")

emit("</svg>")

with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "soc.svg"), "w") as f:
	f.write("\n".join(out) + "\n")
