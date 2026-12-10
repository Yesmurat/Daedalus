YOSYS     ?= yosys
RTL_DIR   := ../rtl
# XLEN=64 synthesizes the RV64 pipeline, into build64/
XLEN      ?= 32
SUF       := $(filter 64,$(XLEN))
BUILD_DIR := build$(SUF)
TOP       := riscv

# Technology-independent synthesis of the core (rtl/riscv.sv and below)
# only; the ASIC flow (asic/) maps it to real SKY130 cells. rtl/top.sv just
# glues it to rtl/memory/ram.sv, a simulation model ($readmemh/plusarg-
# loaded) rather than hardware - on a chip, the caches and a bus take its
# place.
SIM_ONLY    := $(RTL_DIR)/top.sv $(RTL_DIR)/memory/ram.sv
# The caches and the core around them (rtl/core.sv) aren't part of riscv.sv
NOT_RISCV   := $(RTL_DIR)/core.sv $(wildcard $(RTL_DIR)/cache/*.sv $(RTL_DIR)/bus/*.sv)
RTL_SOURCES := $(filter-out $(SIM_ONLY) $(NOT_RISCV),$(wildcard $(RTL_DIR)/*.sv $(RTL_DIR)/*/*.sv))

READ := read_verilog -sv $(RTL_SOURCES); chparam -set XLEN $(XLEN) $(TOP); hierarchy -check -top $(TOP)

# Fails the build on combinational loops, multiple/undriven drivers
# (check -assert) or any inferred latch, rather than just logging them.
CHECKS := check -assert; select -assert-none t:\$$_DLATCH*

.PHONY: all clean

all: $(BUILD_DIR)/generic.stat

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

# Technology-independent synthesis: generic gate/flip-flop counts, plus a
# flattened gate-level netlist that `make synth-test` re-runs riscv-tests
# against. The netlist module is renamed so it can sit behind
# sim/netlist_wrapper.sv, which supplies the RESET_VECTOR parameter
# rtl/top.sv expects (synthesis flattens parameters away).
$(BUILD_DIR)/$(TOP)_netlist.v: $(RTL_SOURCES) | $(BUILD_DIR)
	$(YOSYS) -q -l $(BUILD_DIR)/generic.log -p "\
		$(READ); \
		synth -top $(TOP) -flatten; \
		$(CHECKS); \
		tee -q -o $(BUILD_DIR)/generic.stat stat; \
		rename $(TOP) $(TOP)_netlist; \
		write_verilog -noattr $@"

$(BUILD_DIR)/generic.stat: $(BUILD_DIR)/$(TOP)_netlist.v
	@:

clean:
	rm -rf build build64
