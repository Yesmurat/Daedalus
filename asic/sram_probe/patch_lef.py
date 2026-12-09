#!/usr/bin/env python3
"""Patch an OpenRAM sky130ram macro's LEF for the power grid.

    patch_lef.py <in.lef> <out.lef>

The macro's vdd and gnd pins are thousands of 0.49 um met3 squares (via
landings on its internal rails), and in two columns the vdd and gnd squares
overlap in the LEF itself. Left as pins, the power-grid tool connects to
whichever it reaches - with met3 bridges into the macro, and shorts where
the squares overlap. This keeps as pins only the squares in the columns the
probe's pdn.tcl straps (KEEP, x of each square's left edge) and turns every
other power square into a met3 obstruction, so nothing else touches them.

Only the abstract changes: DRC and LVS read the macro's GDS.
"""
import sys

KEEP = {
    "vdd": {"164.94", "976.8"},
    "gnd": {"160.655", "981.085"},
}


def main(src, dst):
    moved, kept = [], {"vdd": 0, "gnd": 0}
    pin = layer = None
    with open(src) as f, open(dst, "w") as out:
        for line in f:
            t = line.split()
            if t[:1] == ["PIN"] and len(t) == 2 and t[1] in KEEP:
                pin = t[1]
            elif t[:1] == ["END"] and len(t) == 2 and t[1] == pin:
                pin = None
            elif pin and t[:1] == ["LAYER"]:
                layer = line                          # written with a kept shape
                continue
            elif pin and t[:1] == ["RECT"]:
                x0, y0, x1, y1 = t[1:5]
                if float(x0) == float(x1) or float(y0) == float(y1):
                    continue                          # zero-area shape
                if x0 not in KEEP[pin]:
                    moved.append(line)
                    continue
                kept[pin] += 1
                if layer:
                    out.write(layer)
                    layer = None
            elif t == ["OBS"]:
                out.write(line)
                out.write("   LAYER  met3 ;\n")
                out.writelines(moved)
                continue
            out.write(line)
    print(f"kept {kept['vdd']} vdd and {kept['gnd']} gnd squares as pins; "
          f"{len(moved)} power squares made obstructions")


if __name__ == "__main__":
    main(*sys.argv[1:3])
