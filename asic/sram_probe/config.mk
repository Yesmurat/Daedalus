# OpenROAD-flow-scripts config: the SRAM macro probe (sram_probe.sv). Not
# part of the core; it checks that a sky130ram macro gets through the flow,
# DRC and LVS before the caches use them.
#
# Result (Phase 0, see plan.md): not usable as shipped. The power grid
# closes with pdn.tcl and the patched LEF, and the flow routes, but the
# LEF's obstructions miss real metal - the router runs wires through the
# macro (shorts; drc_split.py shows them in the top cell) - and the
# macro's own cells fail the DRC deck.

PROBE_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
SRAM      := sky130_sram_1rw1r_128x256_8
SRAM_DIR  := /OpenROAD-flow-scripts/flow/platforms/sky130ram/$(SRAM)

export DESIGN_NICKNAME = sram_probe
export DESIGN_NAME     = sram_probe
export PLATFORM        = sky130hd

export VERILOG_FILES    = $(PROBE_DIR)/sram_probe.sv $(PROBE_DIR)/sram_stub.v
export SYNTH_BLACKBOXES = $(SRAM)
export SDC_FILE         = $(PROBE_DIR)/constraint.sdc

# The LEF with only the power squares pdn.tcl straps left as pins (see
# patch_lef.py); the Makefile writes it.
export ADDITIONAL_LEFS = /work/asic/build/sram_probe/$(SRAM).lef
export ADDITIONAL_LIBS = $(SRAM_DIR)/$(SRAM)_TT_1p8V_25C.lib
export ADDITIONAL_GDS  = $(SRAM_DIR)/$(SRAM).gds
export CDL_FILES       = $(SRAM_DIR)/$(SRAM).lvs.sp

# A fixed die with room for the macro (1141.7 x 632.5 um), placed by hand
export DIE_AREA            = 0 0 1400 900
export CORE_AREA           = 10 10 1390 890
export MACRO_PLACEMENT_TCL = $(PROBE_DIR)/macro.tcl
export PLACE_DENSITY       = 0.3

export PDN_TCL            = $(PROBE_DIR)/pdn.tcl
export GLOBAL_CONNECT_TCL = $(PROBE_DIR)/global_connect.tcl
