YOSYS     ?= yosys
RTL_DIR   := ../rtl
BUILD_DIR := build
TOP       := riscv

# Synthesizes the core (rtl/riscv.sv and below) only. rtl/top.sv just glues
# it to rtl/memory/imem.sv and dmem.sv, which are simulation models
# ($readmemh/plusarg-loaded, combinational read) rather than hardware - on
# a real target they'd be replaced by block RAM or an external bus.
SIM_ONLY    := $(RTL_DIR)/top.sv $(RTL_DIR)/memory/imem.sv $(RTL_DIR)/memory/dmem.sv
RTL_SOURCES := $(filter-out $(SIM_ONLY),$(wildcard $(RTL_DIR)/*.sv $(RTL_DIR)/*/*.sv))

READ := read_verilog -sv $(RTL_SOURCES); hierarchy -check -top $(TOP)

# Fails the build on combinational loops, multiple/undriven drivers
# (check -assert) or any inferred latch, rather than just logging them.
CHECKS := check -assert; select -assert-none t:\$$_DLATCH*

.PHONY: all clean

all: $(BUILD_DIR)/generic.stat $(BUILD_DIR)/ice40.stat

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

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

# Lattice iCE40 mapping: LUT4 / flip-flop / carry-chain counts for a real
# FPGA family. Area only - no place-and-route, so no Fmax.
$(BUILD_DIR)/ice40.stat: $(RTL_SOURCES) | $(BUILD_DIR)
	$(YOSYS) -q -l $(BUILD_DIR)/ice40.log -p "\
		$(READ); \
		synth_ice40 -top $(TOP); \
		$(CHECKS); \
		tee -q -o $@ stat"

clean:
	rm -rf $(BUILD_DIR)
