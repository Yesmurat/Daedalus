#!/usr/bin/env python3
"""Draws docs/datapath.svg: the core's pipelined datapath, unit for unit and
signal for signal as in rtl/ (signal names are the RTL's).

    python3 docs/datapath.py      # rewrites docs/datapath.svg

Black is data, blue is control. Orange marks the paths that skip a pipeline
register because the memory or register file at their end latches them
itself: the instruction memory is addressed with the next PC, the register
file from the instruction still on the fetch bus, and the data memory from
EX - all a cycle ahead, so each can be synchronous RAM.
"""
import os

W, H = 1720, 1060
TOP, BOT = 100, 850            # pipeline registers' extent
DATA, CTRL, EARLY = "#111111", "#1f5fbf", "#d9822b"

out = []
labels = []  # text goes on last, over every wire


def emit(s):
    out.append(s)


def text(x, y, s, size=10, color=DATA, anchor="start", weight="normal", italic=False):
    style = ' font-style="italic"' if italic else ""
    s = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    # a white halo behind every label keeps it readable where a wire passes
    labels.append(f'<text x="{x}" y="{y}" font-size="{size}" fill="{color}" text-anchor="{anchor}" '
                  f'font-weight="{weight}"{style} stroke="#ffffff" stroke-width="3" '
                  f'stroke-linejoin="round" paint-order="stroke">{s}</text>')


def wire(pts, color=DATA, arrow=True, width=1.3, halo=False):
    d = "M " + " L ".join(f"{x},{y}" for x, y in pts)
    if halo:  # drawn over what it crosses
        emit(f'<path d="{d}" fill="none" stroke="#ffffff" stroke-width="{width + 4}"/>')
    marker = {DATA: "ad", CTRL: "ac", EARLY: "ae"}[color]
    m = f' marker-end="url(#{marker})"' if arrow else ""
    emit(f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{width}"{m}/>')


def dot(x, y, color=DATA):
    emit(f'<circle cx="{x}" cy="{y}" r="2.6" fill="{color}"/>')


def box(x, y, w, h, title, sub=None, dashed=False, size=11):
    dash = ' stroke-dasharray="5,3"' if dashed else ""
    emit(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="#ffffff" stroke="{DATA}" '
         f'stroke-width="1.5"{dash}/>')
    lines = title.split("\n")
    cy = y + h / 2 - (len(lines) - 1) * 6.5 + 4 - (5 if sub else 0)
    for i, l in enumerate(lines):
        text(x + w / 2, cy + i * 13, l, size, anchor="middle", weight="bold")
    if sub:
        for i, l in enumerate(sub.split("\n")):
            text(x + w / 2, cy + len(lines) * 13 + i * 11, l, 9, anchor="middle", italic=True)


def mux(x, y0, y1, labels, sel_label, sel_side="top", w=18, sel_at=None):
    """2/3/4-input mux, inputs on the left at the y's given, output on the right."""
    emit(f'<path d="M {x},{y0} L {x + w},{y0 + 9} L {x + w},{y1 - 9} L {x},{y1} Z" '
         f'fill="#ffffff" stroke="{DATA}" stroke-width="1.5"/>')
    for (yy, lab) in labels:
        text(x + 3, yy + 3, lab, 7.5)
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
    text(x + 16, y0 + h / 2 + 4, "+", 13, anchor="middle", weight="bold")


def lab(x, y, s, color=DATA, anchor="start"):
    text(x, y - 3, s, 9, color, anchor)


# ---------------------------------------------------------------- header
emit(f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" '
     f'font-family="DejaVu Sans, Arial, Helvetica, sans-serif">')
emit('<defs>')
for mid, col in (("ad", DATA), ("ac", CTRL), ("ae", EARLY)):
    emit(f'<marker id="{mid}" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" '
         f'markerHeight="7" orient="auto-start-reverse"><path d="M 0 1 L 10 5 L 0 9 z" fill="{col}"/></marker>')
emit('</defs>')
emit(f'<rect width="{W}" height="{H}" fill="#ffffff"/>')

for x, s in ((260, "Fetch"), (620, "Decode"), (1030, "Execute"), (1385, "Memory"), (1610, "Writeback")):
    text(x, 26, s, 15, anchor="middle", weight="bold")

PC_X, IFID, IDEX, EXMEM, MEMWB = 122, 430, 800, 1250, 1500
X0, X1, X2, X3 = IFID + 14, IDEX + 14, EXMEM + 14, MEMWB + 14
emit(f'<rect x="{PC_X}" y="396" width="14" height="48" fill="#e8eef7" stroke="{DATA}" stroke-width="1.5"/>')
emit(f'<path d="M {PC_X + 3},396 L {PC_X + 7},403 L {PC_X + 11},396" fill="none" stroke="{DATA}" stroke-width="1.2"/>')
text(PC_X + 7, 390, "PC", 10, anchor="middle", weight="bold")
preg(IFID, "IF/ID")
preg(IDEX, "ID/EX")
preg(EXMEM, "EX/MEM")
preg(MEMWB, "MEM/WB")

# rows that run through several stages
R_PREDT, R_PREDC = 305, 320
R_INSTR, R_PC, R_PC4, R_IMM, R_RD = 478, 560, 584, 640, 668
R_ALU, R_MEMRES, R_PCSRC, R_TGT, R_RDX = 470, 432, 600, 682, 744
ctrl = ["RegWrite", "ResultSrc", "MemWrite", "Jump", "Branch", "ALUControl", "ALUSrc",
        "SrcAsrc", "jumpReg", "Mul", "Div", "funct3"]
CY = {c: 112 + 15 * i for i, c in enumerate(ctrl)}
Y_RESULTW, Y_RDW, Y_REGWW = 868, 880, 892
HZ = 920  # hazard unit's top edge

# ================================================================ FETCH
pn_out = mux(36, 398, 442, [(410, "0"), (430, "1")], "predTakenF", "bottom")
pc_out = mux(86, 398, 442, [(410, "0"), (430, "1")], "", "top")
wire([pn_out, (68, 420), (68, 410), (86, 410)])
wire([pc_out, (PC_X, 420)])
dot(112, 420)
wire([(PC_X + 14, 420), (156, 420)], arrow=False)
lab(139, 418, "PCF")
# PCF bus
wire([(156, 200), (156, 572)], arrow=False)
dot(156, 420)

# instruction memory, addressed with the next PC
im_out = mux(176, 456, 500, [(468, "0"), (488, "1")], "StallF", "bottom")
wire([(112, 420), (112, 468), (176, 468)], EARLY)
text(116, 464, "PCF_new", 8.5, EARLY)
wire([(156, 488), (176, 488)])
dot(156, 488)
box(244, 440, 100, 80, "Instruction\nMemory", "synchronous read", dashed=True)
wire([im_out, (244, 478)], EARLY)
text(197, 474, "IMemAddr", 8.5, EARLY)

# PC + 4
adder(230, 556)
wire([(156, 570), (230, 570)])
text(214, 602, "4", 10, anchor="middle")
wire([(220, 598), (230, 598)])
wire([(256, 584), (IFID, 584)])
lab(262, 582, "PCPlus4F")
dot(300, 584)
wire([(300, 584), (300, 640), (24, 640), (24, 410), (36, 410)])
wire([(156, 560), (IFID, 560)])
dot(156, 560)
lab(370, 558, "PCF")

# branch predictor
box(236, 140, 120, 150, "Branch\npredictor", "static rule +\n256 2-bit counters")
wire([(156, 200), (236, 200)])
text(230, 196, "pc", 8, anchor="end")
dot(214, 478, EARLY)
wire([(214, 478), (214, 232), (236, 232)], EARLY)
text(230, 228, "fetch_addr", 8, EARLY, anchor="end")
wire([(344, 478), (IFID, 478)])
lab(378, 476, "RD_instr")
dot(366, 478)
wire([(366, 478), (366, 302), (340, 302), (340, 290)])
text(344, 299, "instr", 8)
wire([(356, 160), (372, 160), (372, 118), (16, 118), (16, 430), (36, 430)])
lab(20, 115, "predTargetF")
wire([(356, 196), (392, 196), (392, R_PREDT), (IFID, R_PREDT)])
text(352, 199, "taken", 8, anchor="end")
text(352, 163, "target", 8, anchor="end")
text(352, 253, "counter", 8, anchor="end")
dot(392, R_PREDT)
wire([(392, R_PREDT), (392, 540), (45, 540), (45, 446)], CTRL)
wire([(356, 250), (380, 250), (380, R_PREDC), (IFID, R_PREDC)])


# ================================================================ DECODE
lab(X0 + 4, R_PREDT - 1, "predTakenD")
wire([(X0, R_PREDT), (IDEX, R_PREDT)])
lab(X0 + 4, R_PREDC - 1, "predCtrD")
wire([(X0, R_PREDC), (IDEX, R_PREDC)])
wire([(X0, R_INSTR), (466, R_INSTR)], arrow=False)
lab(X0 + 2, R_INSTR - 1, "InstrD")
wire([(X0, R_PC), (IDEX, R_PC)])
lab(X0 + 4, R_PC - 1, "PCD")
wire([(X0, R_PC4), (IDEX, R_PC4)])
lab(X0 + 4, R_PC4 - 1, "PCPlus4D")

wire([(466, 215), (466, HZ)], arrow=False, width=2)
dot(466, R_INSTR)
for yy, f in ((222, "6:0"), (240, "14:12"), (258, "31:25")):
    wire([(466, yy), (480, yy)])
    text(469, yy - 3, f, 6.5)
box(480, 104, 104, 186, "Control\nUnit", "decoder")
text(486, 225, "op", 8)
text(486, 243, "funct3", 8)
text(486, 261, "funct7", 8)
for c in ctrl:
    wire([(584, CY[c]), (IDEX, CY[c])], CTRL)
    text(590, CY[c] - 3, c + "D", 8.5, CTRL)
wire([(560, 290), (560, 338), (744, 338), (744, 600), (660, 600), (660, 620)], CTRL)
text(564, 335, "ImmSrcD", 8.5, CTRL)

RF = (606, 378, 120, 168)
box(*RF, "Register\nFile", "synchronous read,\n2-level write bypass")
ra1 = mux(560, 380, 410, [(388, "0"), (402, "1")], "StallD", "top", w=16)
ra2 = mux(560, 416, 446, [(424, "0"), (438, "1")], "", "top", w=16)
wire([(568, 383), (568, 419)], CTRL, arrow=False)
wire([ra1, (RF[0], 395)], EARLY)
wire([ra2, (RF[0], 431)], EARLY)
for yy, s in ((398, "RA1"), (434, "RA2"), (461, "A1"), (477, "A2"), (503, "A3"), (527, "WD3")):
    text(RF[0] + 4, yy, s, 8)
text(RF[0] + RF[2] - 4, RF[1] + RF[3] - 5, "WE3", 8, anchor="end")
dot(372, R_INSTR)
wire([(372, R_INSTR), (372, 360), (520, 360), (520, 388), (560, 388)], EARLY, halo=True)
wire([(520, 388), (520, 424), (560, 424)], EARLY)
text(378, 355, "RD_instr[19:15], [24:20]: read a cycle early", 8.5, EARLY)
wire([(466, 402), (560, 402)])
wire([(466, 438), (560, 438)])
text(471, 399, "Rs1D [19:15]", 8)
text(471, 435, "Rs2D [24:20]", 8)
dot(490, 402)
dot(500, 438)
wire([(490, 402), (490, 458), (RF[0], 458)])
wire([(500, 438), (500, 474), (RF[0], 474)])
wire([(RF[0] + RF[2], 415), (IDEX, 415)])
lab(RF[0] + RF[2] + 4, 414, "RD1")
wire([(RF[0] + RF[2], 495), (IDEX, 495)])
lab(RF[0] + RF[2] + 4, 494, "RD2")

box(606, 620, 100, 40, "Extend")
wire([(466, R_IMM), (606, R_IMM)])
text(471, R_IMM - 3, "[31:7]", 8)
wire([(706, R_IMM), (IDEX, R_IMM)])
lab(752, R_IMM - 1, "ImmExtD")
wire([(466, R_RD), (IDEX, R_RD)])
text(471, R_RD - 3, "RdD [11:7]", 8)

# ================================================================ EXECUTE
for c in ctrl:
    text(X1 + 4, CY[c] - 3, c + "E", 8.5, CTRL)
for c in ("RegWrite", "ResultSrc", "MemWrite", "Mul", "Div", "funct3"):
    wire([(X1, CY[c]), (EXMEM, CY[c])], CTRL)
for c in ("Jump", "Branch", "ALUControl", "ALUSrc", "SrcAsrc", "jumpReg"):
    wire([(X1, CY[c]), (X1 + 66, CY[c])], CTRL, arrow=False)
lab(X1 + 4, R_PREDT - 1, "predTakenE")
wire([(X1, R_PREDT), (1180, R_PREDT), (1180, 566)], CTRL)
lab(X1 + 4, R_PREDC - 1, "predCtrE")
wire([(X1, R_PREDC), (X1 + 66, R_PREDC)], CTRL, arrow=False)
for yy, s in ((700, "ForwardAE (one-hot)"), (716, "ForwardBE (one-hot)")):
    wire([(X1, yy), (X1 + 66, yy)], CTRL, arrow=False)
    text(X1 + 4, yy - 3, s, 8.5, CTRL)

# forwarding
# one-hot: the register file, WB's two results, MEM's ALU result
fa = mux(852, 402, 458, [(410, ""), (422, ""), (434, ""), (446, "")], "ForwardAE", "bottom")
fb = mux(852, 482, 538, [(490, ""), (502, ""), (514, ""), (526, "")], "ForwardBE", "bottom")
wire([(X1, 410), (852, 410)])
lab(X1 + 4, 408, "RD1E")
wire([(X1, 490), (852, 490)])
lab(X1 + 4, 488, "RD2E")
# operand muxes
sa = mux(920, 400, 446, [(410, "0"), (436, "1")], "SrcAsrcE", "bottom")
sb = mux(920, 494, 540, [(504, "0"), (530, "1")], "ALUSrcE", "top")
wire([fa, (896, 430), (896, 436), (920, 436)])
wire([fb, (900, 510), (900, 504), (920, 504)])
dot(880, 430)
dot(892, 510)
text(884, 482, "SrcAE_input1", 8)
text(896, 574, "WriteDataE", 8)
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
text(944, 419, "SrcAE", 8)
text(944, 513, "SrcBE", 8)
wire([(1003, 386), (1003, 413)], CTRL)
text(1003, 382, "ALUControlE", 8.5, CTRL, anchor="middle")
wire([(1030, R_ALU), (EXMEM, R_ALU)])
lab(1062, R_ALU - 1, "ALUResultE")

# branch compare, redirect decision
box(972, 574, 76, 38, "Branch\nunit", size=9)
dot(950, 423)
wire([(950, 423), (950, 584), (972, 584)])
dot(958, 517)
wire([(958, 517), (958, 602), (972, 602)])
wire([(1048, 593), (1120, 593)])
text(1060, 606, "branchTakenE", 8)
box(1120, 566, 102, 54, "Redirect?", "mispredict or jalr")
text(1171, 634, "JumpE, BranchE, jumpRegE", 8, CTRL, anchor="middle")
wire([(1222, R_PCSRC), (EXMEM, R_PCSRC)], CTRL)
text(1226, R_PCSRC + 11, "PCSrcE", 7.5, CTRL)
# predictor update, back to fetch along the top
dot(1112, 593)
wire([(1112, 593), (1112, 52), (296, 52), (296, 140)], CTRL)
text(690, 48, "predictor update: BranchE, PCE, ImmExtE[31], branchTakenE, predCtrE", 8.5, CTRL, anchor="middle")

# branch / jump target
tb = mux(930, 650, 690, [(660, "0"), (680, "1")], "jumpRegE", "bottom")
dot(826, R_PC)
wire([(826, R_PC), (826, 660), (930, 660)])
wire([(880, 430), (880, 836)], arrow=False)
wire([(880, 680), (930, 680)])
dot(880, 680)
adder(990, 650, 60)
wire([tb, (990, 664)])
wire([(906, R_IMM), (906, 696), (990, 696)])
wire([(1016, 680), (1150, 680), (1150, 672), (1166, 672)])
text(1020, 676, "PCTargetE", 8)
text(1020, 704, "bit 0 cleared for jalr", 7.5, italic=True)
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
box(1030, 760, 120, 40, "Multiplier", "4 × 16×16")
box(1030, 808, 120, 38, "Divider", "1 bit/cycle, 34 cycles")
wire([(892, 510), (892, 836)], arrow=False)
wire([(880, 774), (1030, 774)])
wire([(892, 788), (1030, 788)])
wire([(880, 820), (1030, 820)])
wire([(892, 836), (1030, 836)])
dot(880, 774)
dot(892, 788)
text(900, 771, "rs1", 8)
text(900, 785, "rs2", 8)
wire([(1150, 780), (EXMEM, 780)])
text(1156, 777, "partial products", 8)
wire([(1150, 827), (EXMEM, 827)])
text(1156, 824, "result (held)", 8)
wire([(1090, 846), (1090, HZ)], CTRL)
text(1094, 862, "DivBusyE", 8.5, CTRL)
text(1154, 845, "start: DivE·!RedirectM", 8, CTRL)

# data memory, addressed from EX by its own adder: rs1 + imm
DM = (1320, 372, 90, 84)
box(*DM, "Data\nMemory", "synchronous read", dashed=True, size=10)
adder(1060, 376)
dot(886, 430)
wire([(886, 430), (886, 386), (1060, 386)])
dot(1054, R_IMM)
wire([(1054, R_IMM), (1054, 422), (1060, 422)])
wire([(1086, 404), (1304, 404), (1304, 392), (DM[0], 392)], EARLY, halo=True)
text(1094, 399, "DMemAddrE", 8.5, EARLY)
wire([(892, 548), (1296, 548), (1296, 436), (DM[0], 436)], EARLY, halo=True)
dot(892, 548)
text(1180, 543, "DMemWDataE", 8.5, EARLY)
text(DM[0] + 4, 395, "A", 8)
text(DM[0] + 4, 439, "WD", 8)
wire([(DM[0] + 45, 330), (DM[0] + 45, DM[1])], EARLY)
text(DM[0] + 45, 326, "DMemWriteE, DMemBEE", 8.5, EARLY, anchor="middle")

# ================================================================ MEMORY
for c in ("RegWrite", "ResultSrc"):
    wire([(X2, CY[c]), (MEMWB, CY[c])], CTRL)
for c in ("RegWrite", "ResultSrc", "MemWrite", "Mul", "Div", "funct3"):
    text(X2 + 4, CY[c] - 3, c + "M", 8.5, CTRL)
for c in ("MemWrite", "Mul", "Div", "funct3"):
    wire([(X2, CY[c]), (X2 + 62, CY[c])], CTRL, arrow=False)
wire([(X2, R_ALU), (1474, R_ALU)])
lab(X2 + 150, R_ALU - 1, "ALUResultM")
dot(1467, R_ALU)
wire([(1467, R_ALU), (1467, 344), (846, 344), (846, 526), (852, 526)])
wire([(846, 446), (852, 446)])
dot(846, 446)
text(1120, 341, "ALUResultM (forwarded)", 8.5)
box(1420, 400, 42, 28, "loadext", size=8)
text(1441, 386, "funct3M, ALUResultM[1:0]", 7, CTRL, anchor="middle")
wire([(DM[0] + DM[2], 414), (1420, 414)])
text(DM[0] + DM[2] - 3, 411, "RD", 8, anchor="end")
mr = mux(1474, 398, 458, [(414, "0"), (432, "1"), (450, "2")], "MulM / DivM", "top", w=16)
wire([(1462, 414), (1474, 414)])
box(1320, 760, 90, 40, "Multiplier", "sum")
wire([(X2, 780), (1320, 780)])
wire([(1410, 780), (1440, 780), (1440, 432), (1474, 432)])
text(1414, 776, "MulResultM", 7.5)
wire([(X2, 827), (1452, 827), (1452, 450), (1474, 450)])
text(1336, 824, "DivResult", 8)
wire([mr, (MEMWB, R_MEMRES)])
# the CSRs and trap logic: a trap, an interrupt or mret redirects fetch too
box(1338, 150, 130, 54, "CSRs, traps", "csr.sv: exceptions,\ninterrupts, mret", size=10)
wire([(X2, R_PCSRC), (1272, R_PCSRC), (1272, 192), (1338, 192)], CTRL)
text(1278, 189, "PCSrcM", 7.5, CTRL)
wire([(X2, R_TGT), (1280, R_TGT), (1280, 170), (1338, 170)])
text(1284, 167, "PCTargetM", 7.5)
text(1412, 220, "ExcM, CsrM, MretM, irq_*", 7.5, CTRL, anchor="middle")
# redirect back to fetch, along the top
wire([(1370, 150), (1370, 78), (95, 78), (95, 402)], CTRL)
text(640, 75, "RedirectM: mispredict, jalr, trap, mret", 8.5, CTRL)
wire([(1392, 150), (1392, 66), (76, 66), (76, 430), (86, 430)])
text(640, 63, "RedirectTargetM", 8.5)
wire([(1350, 204), (1350, 231), (1290, 231), (1290, HZ)], CTRL)
text(1294, 712, "RedirectM", 8.5, CTRL)
for yy, s in ((R_PC4, "PCPlus4M"), (R_IMM, "ImmExtM")):
    wire([(X2, yy), (1474, yy)])
    lab(X2 + 62, yy - 1, s)
wire([(X2, R_RDX), (MEMWB, R_RDX)])
lab(X2 + 62, R_RDX - 1, "RdM")
# every result that isn't MEM's own, merged before MEM/WB
xr = mux(1474, 464, 652, [(R_ALU, "00"), (R_PC4, "10"), (R_IMM, "11")], "ResultSrcM", "bottom", w=16)
wire([(1494, CY["ResultSrc"]), (1494, 664), (1482, 664), (1482, 656.5)], CTRL, arrow=False)
dot(1494, CY["ResultSrc"])
wire([xr, (MEMWB, xr[1])])
dot(1312, R_RDX)
wire([(1312, R_RDX), (1312, HZ)], CTRL)

# ================================================================ WRITEBACK
for c in ("RegWrite", "ResultSrc"):
    text(X3 + 4, CY[c] - 3, c + "W", 8.5, CTRL)
wire([(X3, CY["ResultSrc"]), (1579, CY["ResultSrc"]), (1579, 424)], CTRL)
rm = mux(1570, 420, 572, [(R_MEMRES, "1"), (xr[1], "0")], "ResultSrcW = 01", "top")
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
text(1160, 353, "MemResultW (forwarded)", 8.5)
text(1160, 365, "ExecResultW (forwarded)", 8.5)
wire([(X3, R_RDX), (1530, R_RDX), (1530, Y_RDW), (580, Y_RDW), (580, 500), (RF[0], 500)])
lab(X3 + 4, R_RDX - 1, "RdW")
wire([(X3, CY["RegWrite"]), (1546, CY["RegWrite"]), (1546, Y_REGWW), (716, Y_REGWW), (716, RF[1] + RF[3])], CTRL)
text(1550, 150, "RegWriteW", 8.5, CTRL)

# ================================================================ HAZARD UNIT
emit(f'<rect x="40" y="{HZ}" width="1440" height="40" rx="8" fill="#f4f7fc" stroke="{CTRL}" stroke-width="1.5"/>')
text(760, HZ + 18, "Hazard Unit", 12, CTRL, anchor="middle", weight="bold")
text(760, HZ + 32, "forwarding selects (a stage early) · result-use stalls · divide stalls · memory stalls · redirect flushes", 8.5, CTRL, anchor="middle")
wire([(125, HZ), (125, 444)], CTRL)
text(129, HZ - 6, "StallF", 8.5, CTRL)
wire([(125, 526), (185, 526), (185, 509)], CTRL, arrow=False)
dot(125, 526, CTRL)
wire([(433, HZ), (433, BOT)], CTRL)
wire([(441, HZ), (441, BOT)], CTRL)
text(429, HZ - 6, "StallD", 8.5, CTRL, anchor="end")
text(445, 862, "FlushD", 8.5, CTRL)
dot(433, 906, CTRL)
wire([(433, 906), (548, 906), (548, 372), (568, 372), (568, 383)], CTRL, arrow=False)
wire([(784, HZ), (784, 700), (IDEX, 700)], CTRL)
wire([(792, HZ), (792, 716), (IDEX, 716)], CTRL)
text(778, 697, "ForwardAD", 8.5, CTRL, anchor="end")
text(778, 713, "ForwardBD", 8.5, CTRL, anchor="end")
wire([(803, HZ), (803, BOT)], CTRL)
wire([(811, HZ), (811, BOT)], CTRL)
text(799, 862, "StallE", 8.5, CTRL, anchor="end")
text(815, 862, "FlushE", 8.5, CTRL)
wire([(1257, HZ), (1257, BOT)], CTRL)
text(1253, 862, "FlushM", 8.5, CTRL, anchor="end")
wire([(1262, HZ), (1262, BOT)], CTRL)
text(1253, 877, "StallM", 8.5, CTRL, anchor="end")
wire([(1474, HZ), (1474, 860), (1507, 860), (1507, BOT)], CTRL)
text(1478, 908, "StallW", 8.5, CTRL)
# the memories' stall inputs, from outside the core
for x, s in ((250, "IMemStall (instruction memory)"), (1330, "DMemStall (data memory)")):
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
text(306, LY + 4, "addressed a cycle ahead: skips a pipeline register, latched by the memory / register file itself", 10)
emit(f'<rect x="900" y="{LY - 7}" width="30" height="14" fill="#ffffff" stroke="{DATA}" stroke-width="1.5" stroke-dasharray="5,3"/>')
text(936, LY + 4, "outside the core: the memories are the SoC's (or the testbench's)", 10)
text(40, LY + 26, "Signal names are the RTL's (rtl/datapath.sv, rtl/control/hazard.sv). Reset, validD and the RVFI trace port are left out.", 9.5, "#555555")

out.extend(labels)
emit("</svg>")

path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "datapath.svg")
with open(path, "w") as f:
    f.write("\n".join(out) + "\n")
print(f"wrote {path}")
