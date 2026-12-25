#!/usr/bin/env python3
"""
Draws docs/images/memory.svg: the core's memory system - the L1 caches
(rtl/cache/), the bus masters (rtl/bus/) and what's around them - module
for module and signal for signal as in rtl/core/core.sv, rtl/cache/l1.sv and
soc/cached_soc.sv.

    python3 docs/figures/memory.py      # rewrites docs/images/memory.svg

Black is data, blue is control (handshakes, stalls, selects). Dashed: a
simulation model.
"""
import os

W, H       = 1300, 700
DATA, CTRL = "#111111", "#1f5fbf"

out    = []
labels = []  # text goes on last, over every wire

def emit(s):
	out.append(s)

def text(x, y, s, size=10, color=DATA, anchor="start", weight="normal", italic=False):

	style = ' font-style="italic"' if italic else ""
	s     = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")

	labels.append(f'<text x="{x}" y="{y}" font-size="{size}" fill="{color}" text-anchor="{anchor}" '
	              f'font-weight="{weight}"{style} stroke="#ffffff" stroke-width="3" '
	              f'stroke-linejoin="round" paint-order="stroke">{s}</text>')

def wire(pts, color=DATA, arrow=True, width=1.3, halo=False):

	d = "M " + " L ".join(f"{x},{y}" for x, y in pts)

	if halo:
		emit(f'<path d="{d}" fill="none" stroke="#ffffff" stroke-width="{width + 4}"/>')

	m = f' marker-end="url(#{"ad" if color == DATA else "ac"})"' if arrow else ""
	emit(f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{width}"{m}/>')

def dot(x, y, color=DATA):
	emit(f'<circle cx="{x}" cy="{y}" r="2.6" fill="{color}"/>')

def box(x, y, w, h, title, sub=None, dashed=False, fill="#ffffff"):

	dash = ' stroke-dasharray="5,3"' if dashed else ""

	emit(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{fill}" stroke="{DATA}" '
	     f'stroke-width="1.5"{dash}/>')

	sub_lines = sub.split("\n") if sub else []
	top       = y + h / 2 - (13 + 12 * len(sub_lines)) / 2 + 10

	text(x + w / 2, top, title, 12, anchor="middle", weight="bold")

	for i, l in enumerate(sub_lines):
		text(x + w / 2, top + 17 + 12 * i, l, 9.5, anchor="middle", italic=True)

def mux_left(x, y0, y1, ins, w=18):

	# A mux facing left: inputs on its right edge, output on its left.

	emit(f'<path d="M {x + w},{y0} L {x},{y0 + 9} L {x},{y1 - 9} L {x + w},{y1} Z" '
	     f'fill="#ffffff" stroke="{DATA}" stroke-width="1.5"/>')

	for yy, lab in ins:
		text(x + w - 3, yy + 3, lab, 8, anchor="end")

	return (x, (y0 + y1) / 2)

emit(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" '
     f'font-family="DejaVu Sans, Arial, Helvetica, sans-serif">')

emit('<defs>')

for mid, col in (("ad", DATA), ("ac", CTRL)):
	emit(f'<marker id="{mid}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" '
	     f'markerHeight="7" orient="auto-start-reverse"><path d="M 0 1 L 10 5 L 0 9 z" fill="{col}"/></marker>')

emit('</defs>')
emit(f'<rect width="{W}" height="{H}" fill="#ffffff"/>')
# the core (rtl/core/core.sv): the pipeline, its caches, the arbiter, the bus
# masters
emit(f'<rect x="16" y="50" width="914" height="560" rx="10" fill="#f6f8fc" stroke="{CTRL}" '
     f'stroke-width="1.5" stroke-dasharray="7,4"/>')

for x, s in ((95, "Pipeline"), (455, "L1 caches"), (760, "Bus"), (1160, "Memory, peripherals")):
	text(x, 34, s, 15, anchor="middle", weight="bold")

# ---------------------------------------------------------------- blocks
CORE = (30, 70, 130, 400)
box(*CORE, "riscv", "rtl/core/riscv.sv:\nthe pipeline", fill="#e8eef7")
text(918, 70, "core (rtl/core/core.sv)", 12, CTRL, anchor="end", weight="bold")
IC = (350, 70, 210, 140)
box(*IC, "Instruction cache", "icache.sv: ICACHE_WAYS-way (4),\nICACHE_BYTES in LINE_BYTES lines;\n"
    "every way read with IMemAddr,\na cycle ahead; LRU replacement")
DC = (350, 250, 210, 180)
box(*DC, "Data cache", "dcache.sv: DCACHE_WAYS-way (2),\nLRU; WRITE_BACK: dirty lines,\nwritten back before a refill;\n"
    "else write-through, stores\nqueued in a WB_DEPTH-entry\nwrite buffer")
IOP = (350, 500, 210, 80)
box(*IOP, "I/O port", "bus/io_port.sv: AXI4-Lite\nmaster, from MEM; stalls\nuntil the answer")
ARB = (640, 90, 110, 280)
box(*ARB, "Arbiter", "mem_arbiter.sv:\none at a time:\nD misses, line\nwrites, then\nI fills, then\nD word writes")
AXB = (800, 90, 115, 280)
box(*AXB, "AXI4 master", "bus/axi4_master.sv:\nbursts; outputs\nfrom flip-flops,\nVALID the cycle\nafter; buffers a\nline write's words;\nwaits for B")
MM = (1060, 90, 200, 200)
box(*MM, "Main memory", "axi_mem.sv: AXI4 slave;\nfirst word MEM_LATENCY\ncycles after the address\n"
    "(+MEMLAT), then one a\ncycle; one array, one\naddress map", dashed=True)
PER = (1060, 470, 200, 110)
box(*PER, "Peripherals", "io_axil.sv: AXI4-Lite slave;\nsoc_io.sv: UART, timer,\nmsip; DECERR outside\n0x4000_0000-0x4002_FFFF")

R = CORE[0] + CORE[2]  # the core's right edge

# ---------------------------------------------------------------- instruction port
wire([(R, 100), (IC[0], 100)])
text(R + 8, 96, "IMemAddr", 9)
wire([(IC[0], 140), (R, 140)])
text(R + 8, 136, "RD_instr", 9)
wire([(IC[0], 180), (R, 180)], CTRL)
text(R + 8, 176, "IMemStall", 9, CTRL)
wire([(IC[0], 198), (R, 198)], CTRL)
text(R + 8, 194, "IMemFault: above memory", 8.5, CTRL)

# ---------------------------------------------------------------- data port
wire([(R, 270), (DC[0], 270)])
text(R + 8, 266, "DMemAddrE, DMemWDataE, DMemBEE", 8.5)
wire([(R, 290), (DC[0], 290)], CTRL)
text(R + 8, 286, "DMemReadE/WriteE/FenceIE", 8.5, CTRL)
text(R + 8, 302, "gated by ~io_e: DMemAddrE[63:28] = 4", 8, CTRL, italic=True)
wire([(DC[0], 320), (R, 320)], CTRL)
text(R + 8, 316, "DMemStall (with the I/O port's)", 8.5, CTRL)
wire([(DC[0], 338), (R, 338)], CTRL)
text(R + 8, 334, "DMemFault (or io_fault)", 8.5, CTRL)
# the I/O port takes an access with io_e, into MEM
dot(332, 270)
wire([(332, 270), (332, 520), (IOP[0], 520)])
dot(340, 290, CTRL)
wire([(340, 290), (340, 536), (IOP[0], 536)], CTRL)
text(326, 515, "address, data", 8, anchor="end")
text(326, 550, "read, write if io_e", 8, CTRL, anchor="end")
# RD_data: the cache's word, or the I/O port's
mx = mux_left(200, 345, 470, [(370, "0"), (450, "1")])
wire([(DC[0], 370), (218, 370)])
text(DC[0] - 30, 366, "cache_rd", 8, anchor="end")
wire([(IOP[0], 562), (232, 562), (232, 450), (218, 450)])
text(IOP[0] - 30, 574, "io_rd", 8, anchor="end")
wire([(mx[0], mx[1]), (R, mx[1])])
text(R + 4, mx[1] - 4, "RD_data", 8.5)
wire([(IOP[0] + 20, IOP[1] + IOP[3]), (IOP[0] + 20, 590), (209, 590), (209, 465.5)], CTRL)
text(214, 586, "io_sel", 8, CTRL)

# io_fault: an I/O access refused - the pipeline traps (DMemFault)
wire([(IOP[0] + 40, IOP[1] + IOP[3]), (IOP[0] + 40, 604), (110, 604), (110, CORE[1] + CORE[3])], CTRL)
text(118, 601, "io_fault: into DMemFault, an access fault", 8, CTRL)

# ---------------------------------------------------------------- fence.i: the data cache has the instruction cache drop its lines
wire([(470, DC[1]), (470, IC[1] + IC[3])], CTRL)
wire([(440, IC[1] + IC[3]), (440, DC[1])], CTRL)
text(476, 234, "ic_inval (fence.i)", 8, CTRL)
text(434, 234, "inv_ack", 8, CTRL, anchor="end")

# ---------------------------------------------------------------- caches to the arbiter
IR = IC[0] + IC[2]
DR = DC[0] + DC[2]
wire([(IR, 110), (ARB[0], 110)])
text(IR + 8, 106, "i_req", 8.5)
wire([(ARB[0], 140), (IR, 140)], CTRL)
text(IR + 8, 136, "ready, valid", 8.5, CTRL)
wire([(DR, 290), (ARB[0], 290)])
text(DR + 8, 286, "d_req", 8.5)
wire([(ARB[0], 330), (DR, 330)], CTRL)
text(DR + 8, 326, "ready, valid", 8.5, CTRL)

# ---------------------------------------------------------------- arbiter to the AXI4 master
AR = ARB[0] + ARB[2]
wire([(AR, 180), (AXB[0], 180)])
text(AR + 4, 172, "m_req", 8.5)
wire([(AXB[0], 240), (AR, 240)], CTRL)
text(AR + 4, 236, "ready,", 8.5, CTRL)
text(AR + 4, 254, "valid", 8.5, CTRL)

# ---------------------------------------------------------------- the AXI4 link
AX = AXB[0] + AXB[2]
wire([(AX, 160), (MM[0], 160)])
text(AX + 24, 140, "AW, W, AR: line bursts,", 8.5)
text(AX + 24, 154, "word writes single", 8.5)
wire([(MM[0], 240), (AX, 240)])
text(AX + 24, 234, "R, B", 8.5)

# ---------------------------------------------------------------- read data, straight to both caches
wire([(AXB[0] + AXB[2] / 2, AXB[1] + AXB[3]), (AXB[0] + AXB[2] / 2, 450), (600, 450), (600, 180), (IR, 180)], halo=True)
dot(600, 400)
wire([(600, 400), (DR, 400)])
text(AXB[0] + AXB[2] / 2 - 6, 444, "resp_data: a read's line, a word a beat, to both caches", 9, anchor="end")

# ---------------------------------------------------------------- the AXI4-Lite link
IOR = IOP[0] + IOP[2]
wire([(IOR, 520), (PER[0], 520)])
text(IOR + 8, 514, "AW, W, AR: one access at a time", 8.5)
wire([(PER[0], 560), (IOR, 560)])
text(IOR + 8, 574, "R, B: OKAY, or an error (DECERR)", 8.5)

# ---------------------------------------------------------------- notes
notes = [
	"The pipeline's memory ports can stall (IMemStall holds fetch; DMemStall freezes the pipeline), so the caches sit where single-cycle RAM sits in",
	"the plain SoC (soc/soc.sv). The core ends at AXI4 and AXI4-Lite (docs/integration.md); the protocol checkers watch both links (sim/axi/axi4_check.sv, axil_check.sv).",
	"Sizes, ways and policy are parameters: make coremark-cache takes ICACHE, DCACHE, LINE, IWAYS, DWAYS, WBACK, WB and MEMLAT.",
]

for i, n in enumerate(notes):
	text(30, 645 + 15 * i, n, 9.5, "#444444")

emit("\n".join(labels))
emit("</svg>")
path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "images", "memory.svg")

with open(path, "w") as f:
	f.write("\n".join(out) + "\n")

print(f"wrote {path}")
