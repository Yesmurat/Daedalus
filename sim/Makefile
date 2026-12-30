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
NETLIST_SOURCES := $(RTL_DIR)/core/top.sv $(RTL_DIR)/memory/ram.sv $(RTL_DIR)/common/store_lanes.sv \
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

# Retire-record variant (`make -C sim rvfi`): RISCV_FORMAL brings out the
# RVFI port, which +RTRACE=<file> writes one line per instruction
# (+RTRACE_CKPT=<file>: checkpoints only), see rtrace.h. --x-initial 0 because RISCV_FORMAL also drops the
# branch predictor table's zeroing initial block.
RVFI_BUILD_DIR := obj_dir_rvfi

# Cached variant (`make cache-test`): the core behind instruction and data
# caches (rtl/core/core.sv) and a latency-model main memory, one build per cache
# configuration - sizes are parameters; the memory's latency is a plusarg.
ICACHE ?= 4096
DCACHE ?= 4096
LINE   ?= 16
WB     ?= 4
IWAYS  ?= $(or $(WAYS),4)
DWAYS  ?= $(or $(WAYS),2)
WBACK  ?= 1
CACHE_BUILD_DIR := obj_dir_cache_$(ICACHE)_$(DCACHE)_$(LINE)_$(WB)_$(WBACK)_$(IWAYS)_$(DWAYS)
CACHE_SOURCES   := $(filter-out $(RTL_DIR)/core/top.sv,$(RTL_SOURCES)) cache_top.sv axi/axi_mem.sv \
                   axi/axi4_check.sv axi/axil_check.sv ../soc/io_axil.sv $(SOC_IO)

# The chip (`make chip-rtl-test`): soc/chip.sv with main memory off it, seen
# from its pins only. NETLIST_CHIP=<file> builds the routed netlist in its
# place (`make chip-test`, see asic/Makefile). Flip-flops start at random
# (+verilator+rand+reset+2), so the chip must come up from its reset pin.
include ../asic/chip/clock.mk
CHIP_SOURCES   := chip_top.sv axi/axi_mem.sv axi/axi4_check.sv
CHIP_RTL       := $(filter-out $(RTL_DIR)/core/top.sv,$(RTL_SOURCES)) \
                  $(addprefix ../soc/,chip.sv io_axil.sv soc_io.sv uart_tx.sv)
NETLIST_CHIP   ?=
# CHIP_KB=<n>: the RTL with n KB caches, as the chip built with KB=n (asic/chip/config.mk)
CHIP_KB        ?= 2
CHIP_BUILD_DIR ?= obj_dir_chip$(if $(filter-out 2,$(CHIP_KB)),_$(CHIP_KB)k)
CHIP_CACHES    := $(if $(filter-out 2,$(CHIP_KB)),$(foreach c,ICACHE DCACHE,-G$(c)_BYTES=$(word $(CHIP_KB),1024 2048 3072 4096)) \
                  -GDCACHE_WAYS=$(word $(CHIP_KB),2 4 2 2))
CHIP_VFLAGS    ?=

.PHONY: all synth rand rvfi cache chip clean

all: $(BUILD_DIR)/Vtop

synth: $(SYNTH_BUILD_DIR)/Vtop

rand: $(RAND_BUILD_DIR)/Vtop

rvfi: $(RVFI_BUILD_DIR)/Vtop

cache: $(CACHE_BUILD_DIR)/Vtop

chip: $(CHIP_BUILD_DIR)/Vchip_top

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

$(RVFI_BUILD_DIR)/Vtop: $(RTL_SOURCES) $(SOC_IO) sim_main.cpp rvfi.vlt rtrace.h
	$(VERILATOR) --cc --exe --build --trace -Wall \
		-Wno-UNUSEDSIGNAL -Wno-PINMISSING \
		-DRISCV_FORMAL --x-initial 0 -CFLAGS -DRVFI_TRACE \
		--top-module $(TOP) \
		-Mdir $(RVFI_BUILD_DIR) \
		$(addprefix -I,$(RTL_INCDIRS)) rvfi.vlt $(RTL_SOURCES) $(SOC_IO) \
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

$(CHIP_BUILD_DIR)/Vchip_top: $(CHIP_SOURCES) $(if $(NETLIST_CHIP),$(NETLIST_CHIP),$(CHIP_RTL)) \
		chip_main.cpp ../asic/chip/clock.mk
	$(VERILATOR) --cc --exe --build -j 0 --assert --x-assign unique --x-initial unique $(CHIP_VFLAGS) \
		$(if $(NETLIST_CHIP),-DNETLIST -Wno-UNOPTFLAT -Wno-PINMISSING,-Wall -Wno-UNUSEDSIGNAL -GCLK_HZ=$(CHIP_CLK_HZ) $(CHIP_CACHES)) \
		--top-module chip_top -Mdir $(CHIP_BUILD_DIR) \
		$(if $(NETLIST_CHIP),$(CHIP_SOURCES) $(NETLIST_CHIP),$(addprefix -I,$(RTL_INCDIRS)) $(CHIP_SOURCES) $(CHIP_RTL)) \
		--exe chip_main.cpp -CFLAGS -DCLK_HZ=$(CHIP_CLK_HZ) \
		-o Vchip_top

# UNOPTFLAT: Verilator follows the flattened netlist's vectors whole, and
# sees a loop through IMemAddr that isn't one bit by bit - it feeds the
# branch predictor's table, whose read is registered (Yosys's `check`
# finds no loop). The warning is about simulation speed, not correctness.
# -fno-gate: Verilator 5.020 (CI's) miscompiles the netlist's
# multiplier with its gate optimization - the same netlist passes without it,
# with -O0, and with a newer Verilator.
$(SYNTH_BUILD_DIR)/Vtop: $(NETLIST_SOURCES) sim_main.cpp
	$(VERILATOR) --cc --exe --build --trace -Wno-UNOPTFLAT -fno-gate $(NETLIST_VFLAGS) \
		--top-module $(TOP) \
		-Mdir $(SYNTH_BUILD_DIR) \
		$(NETLIST_SOURCES) \
		--exe sim_main.cpp \
		-o Vtop

clean:
	rm -rf obj_dir obj_dir_synth obj_dir_rand obj_dir_rvfi obj_dir_cache_* obj_dir_chip* obj_dir_asic
