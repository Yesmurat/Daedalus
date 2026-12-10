"""
ORFS's sky130hd LVS deck, with a faster Netlist.simplify().

The deck simplifies both netlists before comparing them, and there
Netlist.purge() removes the filler, tap and diode cells one at a time, in
quadratic time: nearly all of the pipeline's LVS, and many hours for the chip.
Flattening those cells, which have nothing in them, removes them at once.
"""

import importlib.util

import klayout.db as db

STOCK = "/OpenROAD-flow-scripts/flow/platforms/sky130hd/lvs/sky130hd_lvs.py"

spec  = importlib.util.spec_from_file_location("sky130hd_lvs", STOCK)
stock = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stock)

THREADS = stock.THREADS


def is_empty(circuit):

	if circuit.dont_purge:
		return False

	return not any(True for _ in circuit.each_device()) and not any(True for _ in circuit.each_subcircuit())


def simplify(netlist):

	netlist.make_top_level_pins()
	netlist.flatten_circuits([c for c in netlist.each_circuit() if is_empty(c)])
	netlist.combine_devices()


def lvs(deck):

	db.Netlist.simplify = simplify

	return stock.lvs(deck)
