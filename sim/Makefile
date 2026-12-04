VERILATOR ?= verilator
RTL_DIR    := ../rtl
BUILD_DIR  := obj_dir
TOP        := top

# rtl/ is organized into subfolders by role (control/, pipeline_registers/,
# memory/, common/), plus a few top-level pipeline files - one level of
# nesting, so a two-pattern wildcard is enough (no need for a recursive find).
RTL_SOURCES := $(wildcard $(RTL_DIR)/*.sv $(RTL_DIR)/*/*.sv)
RTL_INCDIRS := $(sort $(dir $(RTL_SOURCES)))

# Gate-level variant (`make synth-test`): the same testbench and memory
# models, but with the core replaced by Yosys's synthesized netlist behind
# netlist_wrapper.sv. Lint is left at Verilator's defaults here - the
# netlist is machine-generated, so -Wall's style warnings would be noise.
SYNTH_BUILD_DIR := obj_dir_synth
NETLIST         := ../synth/build/riscv_netlist.v
NETLIST_SOURCES := $(RTL_DIR)/top.sv $(RTL_DIR)/memory/imem.sv $(RTL_DIR)/memory/dmem.sv \
                   netlist_wrapper.sv $(NETLIST)

.PHONY: all synth clean

all: $(BUILD_DIR)/Vtop

synth: $(SYNTH_BUILD_DIR)/Vtop

$(BUILD_DIR)/Vtop: $(RTL_SOURCES) sim_main.cpp
	$(VERILATOR) --cc --exe --build --trace -Wall \
		-Wno-UNUSEDSIGNAL \
		--top-module $(TOP) \
		-Mdir $(BUILD_DIR) \
		$(addprefix -I,$(RTL_INCDIRS)) $(RTL_SOURCES) \
		--exe sim_main.cpp \
		-o Vtop

$(SYNTH_BUILD_DIR)/Vtop: $(NETLIST_SOURCES) sim_main.cpp
	$(VERILATOR) --cc --exe --build --trace \
		--top-module $(TOP) \
		-Mdir $(SYNTH_BUILD_DIR) \
		$(NETLIST_SOURCES) \
		--exe sim_main.cpp \
		-o Vtop

clean:
	rm -rf $(BUILD_DIR) $(SYNTH_BUILD_DIR)
