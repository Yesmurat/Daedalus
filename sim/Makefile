VERILATOR ?= verilator
RTL_DIR    := ../rtl
BUILD_DIR  := obj_dir
TOP        := top

# rtl/ is organized into subfolders by role (control/, pipeline_registers/,
# memory/, common/), plus a few top-level pipeline files - one level of
# nesting, so a two-pattern wildcard is enough (no need for a recursive find).
RTL_SOURCES := $(wildcard $(RTL_DIR)/*.sv $(RTL_DIR)/*/*.sv)
# The test top's peripherals (timer, interrupts) are the SoC's
SOC_IO      := ../soc/soc_io.sv ../soc/uart_tx.sv
RTL_INCDIRS := $(sort $(dir $(RTL_SOURCES)))

# Gate-level variant (`make synth-test`): the same testbench and memory
# models, but with the core replaced by Yosys's synthesized netlist behind
# netlist_wrapper.sv. Lint is left at Verilator's defaults here - the
# netlist is machine-generated, so -Wall's style warnings would be noise.
SYNTH_BUILD_DIR := obj_dir_synth
NETLIST         := ../synth/build/riscv_netlist.v
NETLIST_SOURCES := $(RTL_DIR)/top.sv $(RTL_DIR)/memory/ram.sv \
                   netlist_wrapper.sv $(NETLIST) $(SOC_IO)
# Extra Verilator flags for the netlist build (asic/Makefile's gate-level
# test passes some for its standard-cell netlist).
NETLIST_VFLAGS  ?=

# Randomized-initial-state variant (`make rand-test`): every flip-flop and
# memory word starts as a value chosen at random per run (+verilator+seed)
# instead of Verilator's default of zero, so the core must reach a known
# state through its reset alone. That matters since the register file and
# most pipeline datapath fields deliberately aren't reset.
RAND_BUILD_DIR := obj_dir_rand

# Cached variant (`make cache-test`): the core behind instruction and data
# caches (rtl/core.sv) and a latency-model main memory, one build per cache
# configuration - sizes are parameters; the memory's latency is a plusarg.
ICACHE ?= 4096
DCACHE ?= 4096
LINE   ?= 16
WB     ?= 4
IWAYS  ?= $(or $(WAYS),4)
DWAYS  ?= $(or $(WAYS),2)
WBACK  ?= 1
CACHE_BUILD_DIR := obj_dir_cache_$(ICACHE)_$(DCACHE)_$(LINE)_$(WB)_$(WBACK)_$(IWAYS)_$(DWAYS)
CACHE_SOURCES   := $(filter-out $(RTL_DIR)/top.sv,$(RTL_SOURCES)) cache_top.sv axi_mem.sv \
                   axi4_check.sv axil_check.sv ../soc/io_axil.sv $(SOC_IO)

.PHONY: all synth rand cache clean

all: $(BUILD_DIR)/Vtop

synth: $(SYNTH_BUILD_DIR)/Vtop

rand: $(RAND_BUILD_DIR)/Vtop

cache: $(CACHE_BUILD_DIR)/Vtop

$(BUILD_DIR)/Vtop: $(RTL_SOURCES) $(SOC_IO) sim_main.cpp
	$(VERILATOR) --cc --exe --build --trace -Wall \
		-Wno-UNUSEDSIGNAL \
		--top-module $(TOP) \
		-Mdir $(BUILD_DIR) \
		$(addprefix -I,$(RTL_INCDIRS)) $(RTL_SOURCES) $(SOC_IO) \
		--exe sim_main.cpp \
		-o Vtop

$(RAND_BUILD_DIR)/Vtop: $(RTL_SOURCES) $(SOC_IO) sim_main.cpp
	$(VERILATOR) --cc --exe --build --trace -Wall \
		-Wno-UNUSEDSIGNAL \
		--x-assign unique --x-initial unique \
		--top-module $(TOP) \
		-Mdir $(RAND_BUILD_DIR) \
		$(addprefix -I,$(RTL_INCDIRS)) $(RTL_SOURCES) $(SOC_IO) \
		--exe sim_main.cpp \
		-o Vtop

$(CACHE_BUILD_DIR)/Vtop: $(CACHE_SOURCES) sim_main.cpp
	$(VERILATOR) --cc --exe --build --trace -Wall --assert \
		-Wno-UNUSEDSIGNAL \
		--top-module cache_top --prefix Vtop \
		-GICACHE_BYTES=$(ICACHE) -GDCACHE_BYTES=$(DCACHE) -GLINE_BYTES=$(LINE) -GWB_DEPTH=$(WB) \
		-GICACHE_WAYS=$(IWAYS) -GDCACHE_WAYS=$(DWAYS) \
		-GWRITE_BACK="1'b$(WBACK)" -Mdir $(CACHE_BUILD_DIR) \
		$(addprefix -I,$(RTL_INCDIRS)) $(CACHE_SOURCES) \
		--exe sim_main.cpp \
		-o Vtop

# UNOPTFLAT: Verilator follows the flattened netlist's vectors whole, and
# sees a loop through IMemAddr that isn't one bit by bit - it feeds the
# branch predictor's table, whose read is registered (Yosys's `check`
# finds no loop). The warning is about simulation speed, not correctness.
$(SYNTH_BUILD_DIR)/Vtop: $(NETLIST_SOURCES) sim_main.cpp
	$(VERILATOR) --cc --exe --build --trace -Wno-UNOPTFLAT $(NETLIST_VFLAGS) \
		--top-module $(TOP) \
		-Mdir $(SYNTH_BUILD_DIR) \
		$(NETLIST_SOURCES) \
		--exe sim_main.cpp \
		-o Vtop

clean:
	rm -rf $(BUILD_DIR) $(SYNTH_BUILD_DIR) $(RAND_BUILD_DIR) obj_dir_cache_*
