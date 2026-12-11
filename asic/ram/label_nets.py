"""
Labels each routed net of a macro's GDS with its name from the DEF, on its
first wire point (texts on the layers' label datatype). For LVS: in a RAM
the words are alike but for the decoder, and KLayout's compare can search
for hours to pair them; the net names settle it. A label on the wrong net
still fails (a mismatch, or a short: a net of two names).

	label_nets.py <in.def> <in/out.gds> <top cell>
"""

import re
import sys

import klayout.db as db

TEXT		= {"li1": (67, 5), "met1": (68, 5), "met2": (69, 5), "met3": (70, 5), "met4": (71, 5), "met5": (72, 5)}


def main():

	def_path, gds_path, top_name = sys.argv[1:4]
	text		= open(def_path).read()
	units		= int(re.search(r"UNITS DISTANCE MICRONS (\d+)", text).group(1))
	nets		= text[text.index("\nNETS "):text.index("\nEND NETS")]

	layout		= db.Layout()
	layout.read(gds_path)
	top		= layout.cell(top_name)
	scale		= 1.0 / (units * layout.dbu)
	layers		= {k: layout.layer(*v) for k, v in TEXT.items()}

	labelled	= 0
	for blk in nets.split("\n    - ")[1:]:
		name = blk.split()[0].replace("\\", "")
		m = re.search(r"\+ ROUTED (\w+) (?:\d+ )?\( (\d+) (\d+)", blk)
		if not m or m.group(1) not in layers:
			continue

		x, y = round(int(m.group(2)) * scale), round(int(m.group(3)) * scale)
		top.shapes(layers[m.group(1)]).insert(db.Text(name, db.Trans(x, y)))
		labelled += 1

	layout.write(gds_path)
	print("label_nets: %d nets labelled" % labelled)


main()
