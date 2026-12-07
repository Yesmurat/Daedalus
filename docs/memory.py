#!/usr/bin/env python3
"""Draws docs/memory.svg: the core's memory system - the L1 caches
(rtl/cache/) and what's around them - module for module and signal for
signal as in rtl/core.sv, rtl/cache/l1.sv and soc/cached_soc.sv.

    python3 docs/memory.py      # rewrites docs/memory.svg

Black is data, blue is control (handshakes, stalls, selects). Dashed: a
simulation model.
"""
import os

W, H = 1240, 690
DATA, CTRL = "#111111", "#1f5fbf"

out = []
labels = []  # text goes on last, over every wire


def emit(s):
    out.append(s)


def text(x, y, s, size=10, color=DATA, anchor="start", weight="normal", italic=False):
    style = ' font-style="italic"' if italic else ""
    s = s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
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
    top = y + h / 2 - (13 + 12 * len(sub_lines)) / 2 + 10
    text(x + w / 2, top, title, 12, anchor="middle", weight="bold")
    for i, l in enumerate(sub_lines):
        text(x + w / 2, top + 17 + 12 * i, l, 9.5, anchor="middle", italic=True)


def mux_left(x, y0, y1, ins, w=18):
    """A mux facing left: inputs on its right edge, output on its left."""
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
# the core (rtl/core.sv): the pipeline, its caches and the arbiter
emit(f'<rect x="16" y="50" width="874" height="440" rx="10" fill="#f6f8fc" stroke="{CTRL}" '
     f'stroke-width="1.5" stroke-dasharray="7,4"/>')

for x, s in ((95, "Pipeline"), (455, "L1 caches"), (785, "Bus"), (1110, "Main memory")):
    text(x, 34, s, 15, anchor="middle", weight="bold")

# ---------------------------------------------------------------- blocks
CORE = (30, 70, 130, 400)
box(*CORE, "riscv", "rtl/riscv.sv:\nthe pipeline", fill="#e8eef7")
text(878, 70, "core (rtl/core.sv)", 12, CTRL, anchor="end", weight="bold")
IC = (350, 70, 210, 140)
box(*IC, "Instruction cache", "icache.sv: ICACHE_WAYS-way (4),\nICACHE_BYTES in LINE_BYTES lines;\n"
    "every way read with IMemAddr,\na cycle ahead; LRU replacement")
DC = (350, 250, 210, 180)
box(*DC, "Data cache", "dcache.sv: DCACHE_WAYS-way (2),\nLRU; WRITE_BACK: dirty lines,\nwritten back before a refill;\n"
    "else write-through, stores\nqueued in a WB_DEPTH-entry\nwrite buffer")
IO = (350, 515, 210, 60)
box(*IO, "Peripherals", "soc_io.sv: uncached\n(0x4000_0000: UART, timer, ...)")
ARB = (700, 90, 170, 280)
box(*ARB, "Arbiter", "mem_arbiter.sv: one\ntransaction at a time;\nD misses and line writes\n"
    "> I fills > D word writes;\nroutes each read's\nresponse to its cache")
MM = (1010, 130, 200, 200)
box(*MM, "Main memory", "mainmem.sv: first word\nMEM_LATENCY cycles after\nthe request (+MEMLAT),\n"
    "then one a cycle; separate\ninstruction and data arrays\n(req_inst)", dashed=True)

R = CORE[0] + CORE[2]  # the core's right edge

# ---------------------------------------------------------------- instruction port
wire([(R, 100), (IC[0], 100)])
text(R + 8, 96, "IMemAddr", 9)
wire([(IC[0], 140), (R, 140)])
text(R + 8, 136, "RD_instr", 9)
wire([(IC[0], 180), (R, 180)], CTRL)
text(R + 8, 176, "IMemStall", 9, CTRL)

# ---------------------------------------------------------------- data port
wire([(R, 270), (DC[0], 270)])
text(R + 8, 266, "DMemAddrE, DMemWDataE, DMemBEE", 8.5)
wire([(R, 290), (DC[0], 290)], CTRL)
text(R + 8, 286, "DMemReadE, DMemWriteE", 8.5, CTRL)
text(R + 8, 302, "gated by ~io_e: DMemAddrE[31:28] = 4", 8, CTRL, italic=True)
wire([(DC[0], 320), (R, 320)], CTRL)
text(R + 8, 316, "DMemStall", 8.5, CTRL)
# the peripherals take the same access, ungated
dot(332, 270)
wire([(332, 270), (332, 530), (IO[0], 530)])
dot(340, 290, CTRL)
wire([(340, 290), (340, 546), (IO[0], 546)], CTRL)
text(326, 525, "io_addr, io_wdata", 8, anchor="end")
text(326, 560, "io_take, io_write", 8, CTRL, anchor="end")
# RD_data: the cache's word, or a peripheral's
mx = mux_left(200, 345, 470, [(370, "0"), (450, "1")])
wire([(DC[0], 370), (218, 370)])
text(DC[0] - 30, 366, "cache_rd", 8, anchor="end")
wire([(IO[0], 562), (232, 562), (232, 450), (218, 450)])
text(IO[0] - 30, 574, "io_rd", 8, anchor="end")
wire([(mx[0], mx[1]), (R, mx[1])])
text(R + 4, mx[1] - 4, "RD_data", 8.5)
wire([(IO[0] + 20, IO[1] + IO[3]), (IO[0] + 20, 600), (209, 600), (209, 465.5)], CTRL)
text(214, 614, "io_sel_q (registered)", 8, CTRL)

# ---------------------------------------------------------------- caches to the arbiter
IR = IC[0] + IC[2]
DR = DC[0] + DC[2]
wire([(IR, 110), (ARB[0], 110)])
text(IR + 8, 106, "i_req: valid, addr", 8.5)
wire([(ARB[0], 140), (IR, 140)], CTRL)
text(IR + 8, 136, "i_req_ready, i_resp_valid", 8.5, CTRL)
wire([(DR, 290), (ARB[0], 290)])
text(DR + 8, 286, "d_req: valid, write, line,", 8.5)
text(DR + 8, 298, "addr, wdata, be", 8.5)
wire([(ARB[0], 330), (DR, 330)], CTRL)
text(DR + 8, 326, "d_req_ready, d_resp_valid", 8.5, CTRL)

# ---------------------------------------------------------------- arbiter to main memory
AR = ARB[0] + ARB[2]
wire([(AR, 180), (MM[0], 180)])
text(AR + 8, 170, "m_req: valid, write, line,", 8.5)
text(AR + 8, 194, "inst, addr, wdata, be", 8.5)
wire([(MM[0], 240), (AR, 240)], CTRL)
text(AR + 8, 236, "m_req_ready, m_resp_valid", 8.5, CTRL)

# ---------------------------------------------------------------- read data, straight to both caches
MX = MM[0] + MM[2] / 2
wire([(MX, MM[1] + MM[3]), (MX, 470), (680, 470), (680, 180), (IR, 180)], halo=True)
dot(680, 400)
wire([(680, 400), (DR, 400)])
text(MX - 6, 462, "m_resp_data: a read's line, a word per cycle, to both caches", 9, anchor="end")

# ---------------------------------------------------------------- notes
notes = [
    "The pipeline is unchanged: its memory ports can stall (IMemStall holds fetch; DMemStall freezes the pipeline), so the caches sit where single-cycle",
    "RAM sits in the plain SoC (soc/soc.sv). A line write's words follow its request on wdata, one per cycle; a write has no response.",
    "Sizes, ways and policy are parameters: make coremark-cache takes ICACHE, DCACHE, LINE, IWAYS, DWAYS, WBACK, WB and MEMLAT.",
]
for i, n in enumerate(notes):
    text(30, 642 + 15 * i, n, 9.5, "#444444")

emit("\n".join(labels))
emit("</svg>")
path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "memory.svg")
with open(path, "w") as f:
    f.write("\n".join(out) + "\n")
print(f"wrote {path}")
