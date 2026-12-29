#!/usr/bin/env python3
"""
Draws docs/images/datapath.svg: the core's pipelined datapath, unit for unit and
signal for signal as in rtl/ (signal names are the RTL's).

    python3 docs/figures/datapath.py      # rewrites docs/images/datapath.svg

Black is data, blue is control. Orange marks the paths that skip a pipeline
register because the cache at their end latches them itself: the
instruction cache is addressed with the next PC and the data cache from
EX - both a cycle ahead, so their arrays can be synchronous RAM.
"""
import os
import re

W, H              = 1720, 1036
TOP, BOT          = 100, 850            # pipeline registers' extent
DATA, CTRL, EARLY = "#111111", "#1f5fbf", "#d9822b"
# the drawing is laid out in W x H and scaled by S; labels are set apart,
# at px(size): larger than the drawing's scale, 10 px at least, in Verdana
# (DejaVu Sans, the fallback, has about the same widths)
S                 = 1.15
# room made where wires bunch: right of each cut, everything moves by its
# step (the stage labels at a register's right edge stay, its wires move off)
XCUT              = [(819, 819, 60), (941, 941, 50), (1032, 1036, 40), (1050, 1052, 30), (1098, 1100, 80), (1230, 1230, 80), (1269, 1269, 45), (1412, 1416, 30), (1463, 1469, 36), (1496, 1496, 30), (1519, 1519, 60)]
YCUT              = [(312, 344, 24), (345, 345, 4), (357, 357, 4)]  # (from, to, step): a stretch, or a cut where from = to
LIFT              = 2.5                 # px each label sits higher: clear of its wire
FONT              = "Verdana, DejaVu Sans, Bitstream Vera Sans, sans-serif"

out    = []
labels = []  # text goes on last, over every wire

def emit(s):
	out.append(s)

def px(size):
	return round(max(10, size * 1.3), 1)

def mx(x):
	return x + sum(d * min(max((x - a) / (b - a), 0), 1) if b > a else d * (x > a) for a, b, d in XCUT)

def my(y):
	return y + sum(d * min(max((y - a) / (b - a), 0), 1) if b > a else d * (y > a) for a, b, d in YCUT)

def spread(s):

	# every coordinate in an emitted shape, through mx/my
	s = re.sub(r"(-?[\d.]+),(-?[\d.]+)", lambda m: f"{mx(float(m.group(1))):g},{my(float(m.group(2))):g}", s)

	def rect(m):

		x, y, w, h = (float(v) for v in m.groups())
		return f'x="{mx(x):g}" y="{my(y):g}" width="{mx(x + w) - mx(x):g}" height="{my(y + h) - my(y):g}"'

	s = re.sub(r'x="(-?[\d.]+)" y="(-?[\d.]+)" width="(-?[\d.]+)" height="(-?[\d.]+)"', rect, s)
	return re.sub(r'cx="(-?[\d.]+)" cy="(-?[\d.]+)"', lambda m: f'cx="{mx(float(m.group(1))):g}" cy="{my(float(m.group(2))):g}"', s)

def text(x, y, s, size=10, color=DATA, anchor="start", weight="normal", italic=False, up=False):

	# up: reads upward, its baseline at x (the glyphs to its left)
	style = ' font-style="italic"' if italic else ""
	s     = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
	X, Y  = mx(x) * S, my(y) * S - (0 if up else LIFT)
	style += f' transform="rotate(-90 {X:g} {Y:g})"' if up else ""
	# a white halo behind every label keeps it readable where a wire passes
	labels.append(f'<text x="{X:g}" y="{Y:g}" font-size="{px(size)}" fill="{color}" text-anchor="{anchor}" '
	              f'font-weight="{weight}"{style} stroke="#ffffff" stroke-width="3" '
	              f'stroke-linejoin="round" paint-order="stroke">{s}</text>')

def wire(pts, color=DATA, arrow=True, width=1.3, halo=False):

	d = "M " + " L ".join(f"{x},{y}" for x, y in pts)

	if halo:  # drawn over what it crosses
		emit(f'<path d="{d}" fill="none" stroke="#ffffff" stroke-width="{width + 4}"/>')

	marker = {DATA: "ad", CTRL: "ac", EARLY: "ae"}[color]
	m      = f' marker-end="url(#{marker})"' if arrow else ""
	emit(f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{width}"{m}/>')

def dot(x, y, color=DATA):
	emit(f'<circle cx="{x}" cy="{y}" r="2.6" fill="{color}"/>')

def box(x, y, w, h, title, sub=None, dashed=False, size=11):

	dash = ' stroke-dasharray="5,3"' if dashed else ""
	emit(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="#ffffff" stroke="{DATA}" '
	     f'stroke-width="1.5"{dash}/>')
	lines = title.split("\n")
	cy    = y + h / 2 - (len(lines) - 1) * 6.5 + 4 - (5 if sub else 0)

	for i, l in enumerate(lines):
		text(x + w / 2, cy + i * 13, l, size, anchor="middle", weight="bold")

	if sub:

		for i, l in enumerate(sub.split("\n")):
			text(x + w / 2, cy + len(lines) * 13 + i * 11, l, 9, anchor="middle", italic=True)

def mux(x, y0, y1, labels, sel_label, sel_side="top", w=18, sel_at=None):

	# 2/3/4-input mux, inputs on the left at the y's given, output on the right.

	emit(f'<path d="M {x},{y0} L {x + w},{y0 + 9} L {x + w},{y1 - 9} L {x},{y1} Z" '
	     f'fill="#ffffff" stroke="{DATA}" stroke-width="1.5"/>')

	for (yy, lab) in labels:
		text(x + 3, yy + 5, lab, 7.5)

	sx = x + w / 2 if sel_at is None else sel_at

	# select stub, labelled beside it so a wire joining it doesn't run
	# through the name

	if sel_side == "top":
		sy = y0 + 4.5
		text(sx + 4, sy - 4, sel_label, 9, CTRL)
		wire([(sx, sy - 9), (sx, sy)], CTRL, arrow=False)

	else:
		sy = y1 - 4.5
		text(sx + 4, sy + 12, sel_label, 9, CTRL)
		wire([(sx, sy + 9), (sx, sy)], CTRL, arrow=False)

	return (x + w, (y0 + y1) / 2)

def preg(x, name, en=None, clr=None, y0=TOP, y1=BOT):

	emit(f'<rect x="{x}" y="{y0}" width="14" height="{y1 - y0}" fill="#e8eef7" '
	     f'stroke="{DATA}" stroke-width="1.5"/>')
	emit(f'<path d="M {x + 3},{y0} L {x + 7},{y0 + 7} L {x + 11},{y0}" fill="none" '
	     f'stroke="{DATA}" stroke-width="1.2"/>')
	text(x + 7, y0 - 6, name, 10, anchor="middle", weight="bold")

def adder(x, y0, h=56):

	emit(f'<path d="M {x},{y0} L {x + 26},{y0 + 14} L {x + 26},{y0 + h - 14} L {x},{y0 + h} '
	     f'L {x},{y0 + h / 2 + 7} L {x + 7},{y0 + h / 2} L {x},{y0 + h / 2 - 7} Z" '
	     f'fill="#ffffff" stroke="{DATA}" stroke-width="1.5"/>')
	text(x + 16, y0 + h / 2 + 4, "+", 13 if h >= 56 else 10, anchor="middle", weight="bold")

def lab(x, y, s, color=DATA, anchor="start"):
	text(x, y - 3, s, 9, color, anchor)

# ---------------------------------------------------------------- header
WS, HS = mx(W) * S, my(H) * S
emit(f'<svg xmlns="http://www.w3.org/2000/svg" width="{WS:g}" height="{HS:g}" '
     f'viewBox="0 0 {WS:g} {HS:g}" font-family="{FONT}">')
emit('<defs>')

for mid, col in (("ad", DATA), ("ac", CTRL), ("ae", EARLY)):
	emit(f'<marker id="{mid}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" '
	     f'markerHeight="7" orient="auto-start-reverse"><path d="M 0 1 L 10 5 L 0 9 z" fill="{col}"/></marker>')

emit('</defs>')
emit(f'<rect width="{WS:g}" height="{HS:g}" fill="#ffffff"/>')
emit(f'<g transform="scale({S})">')
G0 = len(out)

for x, s in ((260, "Fetch"), (620, "Decode"), (1030, "Execute"), (1385, "Memory"), (1610, "Writeback")):
	text(x, 26, s, 15, anchor="middle", weight="bold")

PC_X, IFID, IDEX, EXMEM, MEMWB = 122, 430, 800, 1250, 1500
X0, X1, X2, X3                 = IFID + 14, IDEX + 14, EXMEM + 14, MEMWB + 14
emit(f'<rect x="{PC_X}" y="396" width="14" height="48" fill="#e8eef7" stroke="{DATA}" stroke-width="1.5"/>')
emit(f'<path d="M {PC_X + 3},396 L {PC_X + 7},403 L {PC_X + 11},396" fill="none" stroke="{DATA}" stroke-width="1.2"/>')
text(PC_X + 7, 390, "PC", 10, anchor="middle", weight="bold")
preg(IFID, "IF/ID")
preg(IDEX, "ID/EX")
preg(EXMEM, "EX/MEM")
preg(MEMWB, "MEM/WB")

# rows that run through several stages
R_PREDT, R_PREDC                       = 302, 320
R_INSTR, R_PC, R_PC4, R_IMM, R_RD      = 478, 560, 584, 640, 668
R_ALU, R_MEMRES, R_PCSRC, R_TGT, R_RDX = 470, 406, 600, 682, 744
ctrl = ["RegWrite", "ResultSrc", "MemWrite", "Jump", "Branch", "ALUControl", "ALUSrc",
        "SrcAsrc", "jumpReg", "Mul", "Div", "funct3"]
CY                        = {c: 112 + 15 * i for i, c in enumerate(ctrl)}
Y_RESULTW, Y_RDW, Y_REGWW = 866, 884, 902
HZ                        = 920  # hazard unit's top edge

# ================================================================ FETCH
pn_out = mux(36, 398, 442, [(410, "1"), (430, "0")], "", "bottom")
text(49, 474, "predTakenF", 9, CTRL)
pc_out = mux(86, 398, 442, [(410, "1"), (430, "0")], "", "top")
wire([pn_out, (68, 420), (68, 430), (86, 430)])
wire([pc_out, (PC_X, 420)])
dot(112, 420)
wire([(PC_X + 14, 420), (162, 420)], arrow=False)
lab(139, 418, "PCF")
# PCF bus
wire([(162, 200), (162, 572)], arrow=False)
dot(162, 420)

# instruction memory, addressed with the next PC
im_out = mux(176, 456, 500, [(468, "0"), (488, "1")], "StallF", "bottom")
wire([(112, 420), (112, 468), (176, 468)], EARLY)
text(108, 460, "PCF_new", 8.5, EARLY, anchor="end")
wire([(162, 488), (176, 488)])
dot(162, 488)
box(256, 440, 100, 80, "I$")
wire([im_out, (256, 478)], EARLY)
text(197, 490, "IMemAddr", 8.5, EARLY)

# PC + 4
adder(230, 564, 40)  # clear of the PCF row above it
wire([(162, 570), (230, 570)])
text(214, 602, "4", 10, anchor="middle")
wire([(220, 598), (230, 598)])
wire([(256, 584), (IFID, 584)])
lab(262, 582, "PCPlus4F")
dot(300, 584)
wire([(300, 584), (300, 640), (24, 640), (24, 430), (36, 430)])
wire([(162, 560), (IFID, 560)])
dot(162, 560)
lab(370, 558, "PCF")

# branch predictor
box(236, 140, 120, 150, "Branch\nPredictor")
wire([(162, 200), (236, 200)])
text(230, 196, "pc", 8, anchor="end")
dot(214, 478, EARLY)
wire([(214, 478), (214, 232), (236, 232)], EARLY)
text(230, 228, "fetch_addr", 8, EARLY, anchor="end")
wire([(356, 478), (IFID, 478)])
text(360, 494, "RD_instr", 9)
dot(366, 478)
wire([(366, 478), (366, 302), (340, 302), (340, 290)])
text(370, 345, "instr", 8)
wire([(356, 160), (372, 160), (372, 118), (16, 118), (16, 410), (36, 410)])
lab(102, 115, "predTargetF")
wire([(356, 196), (392, 196), (392, R_PREDT), (IFID, R_PREDT)])
text(352, 199, "taken", 8, anchor="end")
text(352, 163, "target", 8, anchor="end")
text(352, 253, "counter", 8, anchor="end")
dot(420, R_PREDT)
wire([(420, R_PREDT), (420, 540), (45, 540), (45, 446)], CTRL)
wire([(356, 250), (380, 250), (380, R_PREDC), (IFID, R_PREDC)])

# ================================================================ DECODE
lab(470, R_PREDT - 1, "predTakenD")
wire([(X0, R_PREDT), (IDEX, R_PREDT)])
lab(470, R_PREDC - 1, "predCtrD")
wire([(X0, R_PREDC), (IDEX, R_PREDC)])
wire([(X0, R_INSTR), (466, R_INSTR)], arrow=False)
text(470, 492, "InstrD", 9)
wire([(X0, R_PC), (IDEX, R_PC)])
lab(470, R_PC - 1, "PCD")
wire([(X0, R_PC4), (IDEX, R_PC4)])
lab(470, R_PC4 - 1, "PCPlus4D")

wire([(466, 215), (466, HZ)], arrow=False, width=2)
dot(466, R_INSTR)

for yy, f in ((222, "6:0"), (240, "14:12"), (258, "31:25")):
	wire([(466, yy), (500, yy)])
	text(469, yy - 3, f, 6.5)

box(500, 104, 104, 180, "Control\nUnit")
text(506, 225, "op", 8)
text(506, 243, "funct3", 8)
text(506, 261, "funct7", 8)

for c in ctrl:
	wire([(604, CY[c]), (IDEX, CY[c])], CTRL)
	text(610, CY[c] - 3, c + "D", 8.5, CTRL)

wire([(580, 284), (580, 338), (770, 338), (770, 600), (660, 600), (660, 620)], CTRL)
text(584, 335, "ImmSrcD", 8.5, CTRL)

RF = (606, 378, 120, 168)
box(*RF, "Register\nFile")

for yy, s in ((461, "A1"), (477, "A2"), (503, "A3"), (527, "WD3")):
	text(RF[0] + 4, yy, s, 8)

text(RF[0] + RF[2] - 4, RF[1] + RF[3] - 5, "WE3", 8, anchor="end")
wire([(466, 402), (540, 402), (540, 458), (RF[0], 458)])
wire([(466, 438), (550, 438), (550, 474), (RF[0], 474)])
text(471, 399, "Rs1D [19:15]", 8)
text(471, 435, "Rs2D [24:20]", 8)
wire([(RF[0] + RF[2], 415), (IDEX, 415)])
lab(RF[0] + RF[2] + 4, 414, "RD1")
wire([(RF[0] + RF[2], 495), (IDEX, 495)])
lab(RF[0] + RF[2] + 4, 494, "RD2")

box(606, 620, 100, 40, "Extend")
wire([(466, R_IMM), (606, R_IMM)])
text(471, R_IMM - 3, "[31:7]", 8)
wire([(706, R_IMM), (IDEX, R_IMM)])
lab(722, R_IMM - 1, "ImmExtD")
wire([(466, R_RD), (IDEX, R_RD)])
text(471, R_RD - 3, "RdD [11:7]", 8)

# an illegal CSR access joins ID's other exceptions
box(606, 748, 100, 40, "CSR Check", size=10)
wire([(466, 768), (606, 768)])
text(471, 765, "[31:12]", 8)
wire([(706, 768), (IDEX, 768)], CTRL)
text(781, 765, "ExcD", 8.5, CTRL, anchor="end")

# ================================================================ EXECUTE
for c in ctrl:
	text(X1 + 4, CY[c] - 3, c + "E", 8.5, CTRL)

for c in ("RegWrite", "ResultSrc", "MemWrite", "Mul", "Div", "funct3"):
	wire([(X1, CY[c]), (EXMEM, CY[c])], CTRL)

# each to what it drives: the ALU, its operand muxes, the jump target mux,
# the redirect; predCtrE joins the predictor update
wire([(X1, CY["ALUControl"]), (1003, CY["ALUControl"]), (1003, 413)], CTRL)
wire([(X1, CY["SrcAsrc"]), (929, CY["SrcAsrc"]), (929, 404.5)], CTRL)
wire([(X1, CY["ALUSrc"]), (1033.5, CY["ALUSrc"]), (1033.5, 556), (929, 556), (929, 535.5)], CTRL)
wire([(X1, CY["jumpReg"]), (1051, CY["jumpReg"]), (1051, 716), (929, 716), (929, 679.5)], CTRL)
dot(1051, 575, CTRL)
wire([(1051, 575), (1120, 575)], CTRL)
wire([(X1, CY["Jump"]), (1150, CY["Jump"]), (1150, 566)], CTRL)
wire([(X1, CY["Branch"]), (1170, CY["Branch"]), (1170, 566)], CTRL)

lab(X1 + 4, R_PREDT - 1, "predTakenE")
wire([(X1, R_PREDT), (1130, R_PREDT), (1130, 566)], CTRL)
lab(X1 + 4, R_PREDC - 1, "predCtrE")
wire([(X1, R_PREDC), (1112, R_PREDC)], CTRL, arrow=False)
dot(1112, R_PREDC, CTRL)

for yy, s in ((700, "ForwardAE"), (716, "ForwardBE")):
	text(X1 + 4, yy - 3, s, 8.5, CTRL)

wire([(X1, 768), (850, 768), (850, 752), (EXMEM, 752)], CTRL)
text(X1 + 4, 765, "ExcE", 8.5, CTRL)

# forwarding
# one-hot: the register file, WB's two results, MEM's ALU result

fa = mux(852, 402, 458, [(410, ""), (422, ""), (434, ""), (446, "")], "", "bottom", sel_at=866)
fb = mux(852, 482, 538, [(490, ""), (502, ""), (514, ""), (526, "")], "", "bottom")
# their selects, from ID/EX: B straight up, A up past B
wire([(X1, 716), (861, 716), (861, 533.5)], CTRL)
wire([(X1, 700), (874, 700), (874, 468), (866, 468), (866, 451)], CTRL)
wire([(X1, 410), (852, 410)])
lab(X1 + 4, 408, "RD1E")
wire([(X1, 490), (852, 490)])
lab(X1 + 4, 488, "RD2E")
# operand muxes
sa = mux(920, 400, 446, [(410, "0"), (436, "1")], "", "top")
sb = mux(920, 494, 540, [(504, "0"), (530, "1")], "", "bottom")
wire([fa, (896, 430), (896, 436), (920, 436)])
wire([fb, (900, 510), (900, 504), (920, 504)])
dot(880, 430)
dot(892, 510)
text(884, 482, "SrcAE_input1", 8)
text(910, 574, "WriteDataE", 8)
wire([(X1, R_PC), (834, R_PC), (834, 392), (910, 392), (910, 410), (920, 410)])
dot(834, R_PC)
lab(X1 + 4, R_PC - 1, "PCE")
wire([(X1, R_IMM), (EXMEM, R_IMM)])
lab(X1 + 4, R_IMM - 1, "ImmExtE")
dot(906, R_IMM)
wire([(906, R_IMM), (906, 530), (920, 530)])

# ALU
emit('<path d="M 976,398 L 1030,428 L 1030,512 L 976,542 L 976,482 L 988,470 L 976,458 Z" '
     f'fill="#ffffff" stroke="{DATA}" stroke-width="1.5"/>')
text(1008, 474, "ALU", 11, anchor="middle", weight="bold")
wire([sa, (976, 423)])
wire([sb, (976, 517)])
text(940, 419, "SrcAE", 8)
text(940, 513, "SrcBE", 8)
wire([(1030, R_ALU), (EXMEM, R_ALU)])
lab(1186, R_ALU - 1, "ALUResultE")

# branch compare, redirect decision
box(972, 574, 76, 38, "Branch\nunit", size=9)
dot(950, 423)
wire([(950, 423), (950, 584), (972, 584)])
dot(958, 517)
wire([(958, 517), (958, 602), (972, 602)])
wire([(1048, 593), (1120, 593)])
text(1050, 625, "branchTakenE", 8, anchor="end")
box(1120, 566, 102, 54, "Redirect?")
wire([(1222, R_PCSRC), (EXMEM, R_PCSRC)], CTRL)
text(1248, 562, "PCSrcE", 7.5, CTRL, anchor="end")
# predictor update, back to fetch along the top
dot(1112, 593)
wire([(1112, 593), (1112, 48), (296, 48), (296, 140)], CTRL)
text(690, 45, "predictor update: BranchE, PCE, ImmExtE[31], branchTakenE, predCtrE", 8.5, CTRL, anchor="middle")

# branch / jump target
tb = mux(920, 644, 684, [(654, "0"), (674, "1")], "", "bottom")
dot(826, R_PC)
wire([(826, R_PC), (826, 654), (920, 654)])
wire([(880, 430), (880, 820)], arrow=False)
wire([(880, 674), (920, 674)])
dot(880, 674)
adder(990, 650, 60)
wire([tb, (990, 664)])
wire([(906, R_IMM), (906, 704), (990, 704)])
wire([(1016, 680), (1150, 680), (1150, 672), (1166, 672)])
text(1020, 676, "PCTargetE", 8)
rd = mux(1166, 660, 704, [(672, "0"), (692, "1")], "BranchE·!branchTakenE", "bottom")
wire([rd, (EXMEM, R_TGT)])
wire([(X1, R_PC4), (830, R_PC4), (830, 726), (1236, 726), (1236, R_PC4), (EXMEM, R_PC4)])
dot(830, R_PC4)
lab(X1 + 4, R_PC4 - 1, "PCPlus4E")
dot(1158, 726)
wire([(1158, 726), (1158, 692), (1166, 692)])

# destination register, on its own lane
wire([(X1, R_RD), (822, R_RD), (822, R_RDX), (EXMEM, R_RDX)])
lab(X1 + 4, R_RD - 1, "RdE")
dot(862, R_RDX)
wire([(862, R_RDX), (862, HZ)], CTRL)

# multiplier (stage 1) and divider
# left of the columns widened above them
box(942, 760, 88, 40, "Multiplier")
box(942, 808, 88, 38, "Divider")
wire([(892, 510), (892, 836)], arrow=False)
wire([(880, 774), (942, 774)])
wire([(892, 788), (942, 788)])
wire([(880, 820), (942, 820)])
wire([(892, 836), (942, 836)])
dot(880, 774)
dot(892, 788)
text(900, 771, "rs1", 8)
text(900, 785, "rs2", 8)
wire([(1030, 780), (EXMEM, 780)])
text(1040, 777, "partial products", 8)
wire([(1030, 827), (EXMEM, 827)])
text(1040, 824, "result (held)", 8)
wire([(986, 846), (986, HZ)], CTRL)
text(990, 862, "DivBusyE", 8.5, CTRL)
text(1040, 841, "start:", 8, CTRL)
text(1040, 853, "DivE·!RedirectM", 8, CTRL)

# data memory, addressed from EX by its own adder: rs1 + imm
DM = (1320, 372, 90, 84)
box(*DM, "D$")
adder(1060, 376)
dot(886, 430)
wire([(886, 430), (886, 386), (1060, 386)])
dot(1054, R_IMM)
wire([(1054, R_IMM), (1054, 422), (1060, 422)])
wire([(1086, 404), (1304, 404), (1304, 392), (DM[0], 392)], EARLY, halo=True)
text(1186, 399, "DMemAddrE", 8.5, EARLY)
wire([(892, 548), (1296, 548), (1296, 436), (DM[0], 436)], EARLY, halo=True)
dot(892, 548)
text(1058, 560, "DMemWDataE", 8.5, EARLY)
text(DM[0] + 4, 395, "A", 8)
text(DM[0] + 4, 439, "WD", 8)
wire([(DM[0] + 45, 344), (DM[0] + 45, DM[1])], EARLY)
text(DM[0] + 45, 342, "DMemWriteE, DMemBEE", 8.5, EARLY, anchor="middle")

# ================================================================ MEMORY
for c in ("RegWrite", "ResultSrc"):
	wire([(X2, CY[c]), (MEMWB, CY[c])], CTRL)

for c in ("RegWrite", "ResultSrc", "MemWrite", "Mul", "Div", "funct3"):
	text(X2 + 4, CY[c] - 3, c + "M", 8.5, CTRL)

wire([(X2, CY["MemWrite"]), (1430, CY["MemWrite"]), (1430, 154)], CTRL)
# MulM and DivM pick MEM's result; funct3M tells loadext the load's width
# under the CSR register file
wire([(X2, CY["Mul"]), (1326, CY["Mul"]), (1326, 320), (1482, 320), (1482, 376.5)], CTRL)
wire([(X2, CY["Div"]), (1334, CY["Div"]), (1334, 327), (1482, 327)], CTRL, arrow=False)
dot(1482, 327, CTRL)
wire([(X2, CY["funct3"]), (1342, CY["funct3"]), (1342, 334), (1436, 334), (1436, 390)], CTRL)
wire([(X2, R_ALU), (1474, R_ALU)])
text(1300, 484, "ALUResultM", 9)
dot(1467, R_ALU)
wire([(1467, R_ALU), (1467, 344), (846, 344), (846, 526), (852, 526)])
wire([(846, 446), (852, 446)])
dot(846, 446)
text(1056, 341, "ALUResultM (forwarded)", 8.5)
box(1420, 390, 42, 28, "loadext", size=8)
dot(1428, R_ALU)
wire([(1428, R_ALU), (1428, 418)])
text(1425, 486, "[1:0]", 7.5, anchor="end")
wire([(DM[0] + DM[2], 404), (1420, 404)])  # into loadext's middle
text(DM[0] + DM[2] - 3, 401, "RD", 8, anchor="end")
# MEM's result: the CSR read, the load, the product or the quotient
mr = mux(1474, 372, 440, [], "", "top", w=16)
wire([(1462, 404), (1474, 404)])
box(1320, 760, 90, 40, "Multiplier")
wire([(X2, 780), (1320, 780)])
wire([(1410, 780), (1465, 780), (1465, 418), (1474, 418)])
text(1365, 757, "MulResultM", 7.5, anchor="middle")
wire([(X2, 827), (1467, 827), (1467, 432), (1474, 432)])
text(1336, 824, "DivResult", 8)
wire([mr, (MEMWB, R_MEMRES)])
# the CSR register file (csr.sv), with the trap logic: a trap, an interrupt
# or mret redirects fetch too. Ports as the register file's: addresses and
# write data in on the left, the read out on the right
CF = (1350, 154, 110, 160)
box(*CF, "CSR Register\nFile", size=10)
wire([(X2, 166), (CF[0], 166)])
text(X2 + 4, 163, "ImmExtM[11:0]", 7.5)
wire([(X2, 182), (CF[0], 182)])
text(X2 + 4, 179, "WriteDataM", 7.5)
wire([(X2, R_TGT), (1280, R_TGT), (1280, 198), (CF[0], 198)])
text(1284, 195, "PCTargetM", 7.5)
wire([(X2, R_PCSRC), (1272, R_PCSRC), (1272, 214), (CF[0], 214)], CTRL)
text(1284, 211, "PCSrcM", 7.5, CTRL)
for yy, t in ((169, "A"), (185, "WD")):
	text(CF[0] + 4, yy, t, 8)
text(CF[0] + CF[2] - 4, 185, "RD", 8, anchor="end")
text(CF[0] + 4, 297, "CsrM, MretM,", 7.5, CTRL)
text(CF[0] + 4, 308, "ExcM, irq_*", 7.5, CTRL)
# its read joins MEM's result
wire([(CF[0] + CF[2], 182), (1470, 182), (1470, 388), (1474, 388)])
# redirect back to fetch, along the top
wire([(1370, CF[1]), (1370, 80), (95, 80), (95, 402)], CTRL)
text(640, 77, "RedirectM: mispredict, jalr, trap, mret", 8.5, CTRL)
wire([(1392, CF[1]), (1392, 64), (76, 64), (76, 410), (86, 410)])
text(640, 61, "RedirectTargetM", 8.5)
wire([(CF[0], 300), (1290, 300), (1290, HZ)], CTRL)
text(1294, 712, "RedirectM", 8.5, CTRL)

for yy, s in ((R_PC4, "PCPlus4M"), (R_IMM, "ImmExtM")):
	wire([(X2, yy), (1474, yy)])
	lab(X2 + 62, yy - 1, s)

wire([(X2, R_RDX), (MEMWB, R_RDX)])
lab(X2 + 62, R_RDX - 1, "RdM")
# every result that isn't MEM's own, merged before MEM/WB
xr = mux(1474, 456, 656, [(R_ALU, "00"), (R_PC4, "10"), (R_IMM, "11")], "", "bottom", w=16)
wire([(1494, CY["ResultSrc"]), (1494, 668), (1482, 668), (1482, 660.5)], CTRL, arrow=False)
dot(1494, CY["ResultSrc"])
wire([xr, (MEMWB, xr[1])])
dot(1312, R_RDX)
wire([(1312, R_RDX), (1312, HZ)], CTRL)

# ================================================================ WRITEBACK
for c in ("RegWrite", "ResultSrc"):
	text(X3 + 4, CY[c] - 3, c + "W", 8.5, CTRL)

wire([(X3, CY["ResultSrc"]), (1579, CY["ResultSrc"]), (1579, 394.5)], CTRL)
rm = mux(1570, 390, 572, [(R_MEMRES, "1"), (xr[1], "0")], "", "top")
text(1588.5, 300, "ResultSrcW = 01", 9, CTRL, anchor="middle", up=True)
wire([(X3, R_MEMRES), (1570, R_MEMRES)])
lab(X3 + 4, R_MEMRES - 1, "MemResultW")
wire([(X3, xr[1]), (1570, xr[1])])
lab(X3 + 4, xr[1] - 1, "ExecResultW")
wire([rm, (1622, rm[1]), (1622, Y_RESULTW), (590, Y_RESULTW), (590, 524), (RF[0], 524)])
text(1628, rm[1] + 4, "ResultW", 10, weight="bold")
# both forwarded to EX, straight from MEM/WB
dot(1530, R_MEMRES)
wire([(1530, R_MEMRES), (1530, 356), (842, 356), (842, 514), (852, 514)])
dot(842, 434)
wire([(842, 434), (852, 434)])
dot(1538, xr[1])
wire([(1538, xr[1]), (1538, 368), (838, 368), (838, 502), (852, 502)])
dot(838, 422)
wire([(838, 422), (852, 422)])
text(1056, 353, "MemResultW (forwarded)", 8.5)
text(1056, 365, "ExecResultW (forwarded)", 8.5)
wire([(X3, R_RDX), (1530, R_RDX), (1530, Y_RDW), (580, Y_RDW), (580, 500), (RF[0], 500)])
lab(X3 + 4, R_RDX - 1, "RdW")
wire([(X3, CY["RegWrite"]), (1546, CY["RegWrite"]), (1546, Y_REGWW), (716, Y_REGWW), (716, RF[1] + RF[3])], CTRL)

# ================================================================ HAZARD UNIT
emit(f'<rect x="40" y="{HZ}" width="1440" height="40" rx="8" fill="#f4f7fc" stroke="{CTRL}" stroke-width="1.5"/>')
text(760, HZ + 18, "Hazard Unit", 12, CTRL, anchor="middle", weight="bold")
text(760, HZ + 32, "forwarding selects (one-hot, a stage early) · result-use stalls · divide stalls · memory stalls · redirect flushes", 8.5, CTRL, anchor="middle")
wire([(125, HZ), (125, 444)], CTRL)
text(129, HZ - 6, "StallF", 8.5, CTRL)
wire([(125, 526), (185, 526), (185, 495.5)], CTRL)
dot(125, 526, CTRL)
wire([(433, HZ), (433, BOT)], CTRL)
wire([(441, HZ), (441, BOT)], CTRL)
text(429, HZ - 6, "StallD", 8.5, CTRL, anchor="end")
text(470, 862, "FlushD", 8.5, CTRL)
wire([(784, HZ), (784, 700), (IDEX, 700)], CTRL)
wire([(792, HZ), (792, 716), (IDEX, 716)], CTRL)
text(778, 697, "ForwardAD", 8.5, CTRL, anchor="end")
text(778, 713, "ForwardBD", 8.5, CTRL, anchor="end")
wire([(803, HZ), (803, BOT)], CTRL)
wire([(811, HZ), (811, BOT)], CTRL)
text(780, 862, "StallE", 8.5, CTRL, anchor="end")
text(815, 862, "FlushE", 8.5, CTRL)
wire([(1257, HZ), (1257, BOT)], CTRL)
text(1253, 862, "FlushM", 8.5, CTRL, anchor="end")
wire([(1262, HZ), (1262, BOT)], CTRL)
text(1253, 877, "StallM", 8.5, CTRL, anchor="end")
wire([(1474, HZ), (1474, 860), (1507, 860), (1507, BOT)], CTRL)
text(1478, 914, "StallW", 8.5, CTRL)

# the caches' stall inputs
for x, s in ((250, "IMemStall (instruction-cache miss)"), (1330, "DMemStall (data-cache miss)")):
	wire([(x, 986), (x, HZ + 40)], CTRL)
	text(x + 5, 984, s, 8.5, CTRL)

text(470, HZ - 6, "Rs1D, Rs2D", 8.5, CTRL)
text(866, HZ - 6, "RdE, RegWriteE, ResultNotALUE", 8.5, CTRL)
text(1094, HZ - 6, "", 8.5, CTRL)
text(1316, HZ - 6, "RdM, RegWriteM", 8.5, CTRL)

# ================================================================ legend
LY = 1018
wire([(40, LY), (80, LY)], DATA)
text(86, LY + 4, "data", 10)
wire([(140, LY), (180, LY)], CTRL)
text(186, LY + 4, "control", 10)
wire([(260, LY), (300, LY)], EARLY)
text(306, LY + 4, "addressed a cycle ahead: skips a pipeline register, latched by the cache itself", 10)

out[G0:] = [spread(e) for e in out[G0:]]
emit("</g>")
out.extend(labels)
emit("</svg>")

path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "images", "datapath.svg")

with open(path, "w") as f:
	f.write("\n".join(out) + "\n")

print(f"wrote {path}")
