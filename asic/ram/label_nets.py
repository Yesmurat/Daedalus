"""
Labels each routed net of a macro's GDS with its name from the DEF, on its
first wire point (texts on the layers' label datatype). For LVS: in a RAM
the words are alike but for the decoder, and KLayout's compare can search
for hours to pair them; the net names settle it. A label on the wrong net
still fails (a mismatch, or a short: a net of two names).

Also draws metal over every pin shape of the macro's LEF: the GDS has the
DEF's pins as pin markers only, and the wire inside can stop partway into
one, while the chip's router connects anywhere on it - an open, which DRC
and the macro's own LVS don't see.

	label_nets.py <in.def> <in/out.gds> <top cell> <macro.lef>
"""

import re
import sys

import klayout.db as db

TEXT = {"li1": (67, 5), "met1": (68, 5), "met2": (69, 5), "met3": (70, 5), "met4": (71, 5), "met5": (72, 5)}

def draw_pins(layout, top, lef_path):

	lef   = open(lef_path).read()
	drawn = 0

	for name, body in re.findall(r"\n  PIN (\S+)\n(.*?)\n  END \1(?=\n)", lef, re.S):

		layer = None

		for l, r in re.findall(r"LAYER (\w+) ;|RECT\s+([\d. ]+) ;", body):

			if l:
				layer = l

				continue

			if layer not in TEXT:
				continue

			box = db.DBox(*(float(v) for v in r.split()))
			top.shapes(layout.layer(TEXT[layer][0], 20)).insert(box.to_itype(layout.dbu))
			drawn += 1

	return drawn

def main():

	def_path, gds_path, top_name, lef_path = sys.argv[1:5]
	text                                   = open(def_path).read()
	units                                  = int(re.search(r"UNITS DISTANCE MICRONS (\d+)", text).group(1))
	nets                                   = text[text.index("\nNETS "):text.index("\nEND NETS")]

	layout = db.Layout()
	layout.read(gds_path)
	top    = layout.cell(top_name)
	scale  = 1.0 / (units * layout.dbu)
	layers = {k: layout.layer(*v) for k, v in TEXT.items()}

	labelled = 0

	for blk in nets.split("\n    - ")[1:]:

		name = blk.split()[0].replace("\\", "")
		m    = re.search(r"\+ ROUTED (\w+) (?:\d+ )?\( (\d+) (\d+)", blk)

		if not m or m.group(1) not in layers:
			continue

		x, y = round(int(m.group(2)) * scale), round(int(m.group(3)) * scale)
		top.shapes(layers[m.group(1)]).insert(db.Text(name, db.Trans(x, y)))
		labelled += 1

	drawn = draw_pins(layout, top, lef_path)
	layout.write(gds_path)
	print("label_nets: %d nets labelled, %d pin shapes drawn" % (labelled, drawn))

main()
