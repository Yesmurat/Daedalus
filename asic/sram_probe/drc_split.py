#!/usr/bin/env python3
"""Split a KLayout DRC report (.lyrdb) by the cell each violation is in.

    drc_split.py <report.lyrdb> <top cell>

KLayout's deep (hierarchical) DRC reports each violation in the cell where
it occurs, in that cell's coordinates. Violations in the top cell are the
design's own; those in the macro's cells are the macro's.
"""
import sys
import xml.etree.ElementTree as ET
from collections import Counter, defaultdict

path, top = sys.argv[1], sys.argv[2]
by_cell = defaultdict(Counter)
example = {}

for _, el in ET.iterparse(path, events=("end",)):
    if el.tag != "item":
        continue
    cat = (el.findtext("category") or "").strip().strip("'")
    cell = (el.findtext("cell") or "").strip().strip("'")
    by_cell[cell][cat] += 1
    if cell == top:
        v = el.find("values/value")
        example.setdefault(cat, v.text[:100] if v is not None and v.text else "")
    el.clear()

own = by_cell.get(top, Counter())
print(f"top cell {top}: {sum(own.values())} violations")
for c, n in own.most_common():
    print(f"  {n:8d}  {c}   e.g. {example[c]}")
others = [(sum(c.values()), cell) for cell, c in by_cell.items() if cell != top]
print(f"other cells: {sum(n for n, _ in others)} violations in {len(others)} cells; largest:")
for n, cell in sorted(others, reverse=True)[:8]:
    print(f"  {n:8d}  {cell}  ({', '.join(f'{k} {v}' for k, v in by_cell[cell].most_common(3))})")
