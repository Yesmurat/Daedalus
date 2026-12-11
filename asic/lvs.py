"""
ORFS's sky130hd LVS deck, with a faster Netlist.simplify().

The deck simplifies both netlists before comparing them, and there
Netlist.purge() removes the filler, tap and diode cells one at a time, in
quadratic time: nearly all of the pipeline's LVS, and many hours for the chip.
Flattening those cells, which have nothing in them, removes them at once.

A RAM macro (asic/ram) in the chip also comes out with its substrate (VNB)
apart from its VSS, the two joined only in the chip, while its schematic has
VSS alone: join them, where every instance of it has them on one net.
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


def join_substrate(netlist):

	for circuit in netlist.each_circuit():
		if not circuit.name.startswith("ram_"):
			continue

		pins = {p.name(): p.id() for p in circuit.each_pin()}
		if "VSS" not in pins or "VNB" not in pins:
			continue

		refs = list(circuit.each_ref())
		nets = [(r.net_for_pin(pins["VSS"]), r.net_for_pin(pins["VNB"])) for r in refs]
		if not refs or any(a is None or b is None or a.expanded_name() != b.expanded_name() for a, b in nets):
			print("lvs.py: %s has VSS and VNB apart in the chip" % circuit.name)
			continue

		circuit.join_nets(circuit.net_for_pin(pins["VSS"]), circuit.net_for_pin(pins["VNB"]))
		circuit.remove_pin(pins["VNB"])
		print("lvs.py: %s: VNB joined to VSS (%d instances)" % (circuit.name, len(refs)))


def simplify(netlist):

	netlist.make_top_level_pins()
	netlist.flatten_circuits([c for c in netlist.each_circuit() if is_empty(c)])
	netlist.combine_devices()
	join_substrate(netlist)


def lvs(deck):

	db.Netlist.simplify = simplify

	return stock.lvs(deck)
