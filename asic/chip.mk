# OpenROAD-flow-scripts design config: the chip (soc/chip.sv) - the core, its
# L1 caches and the peripherals - in SkyWater SKY130 (sky130hd standard
# cells). The caches' arrays are flip-flops, like the register file, or
# RAM macros (RAMS=1).

ASIC_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
ROOT_DIR := $(patsubst %/,%,$(dir $(ASIC_DIR)))

export DESIGN_NICKNAME = daedalus_chip
export DESIGN_NAME     = chip
export PLATFORM        = sky130hd

export VERILOG_FILES = $(filter-out %/rtl/top.sv %/memory/ram.sv,\
                       $(sort $(wildcard $(ROOT_DIR)/rtl/*.sv $(ROOT_DIR)/rtl/*/*.sv))) \
                       $(addprefix $(ROOT_DIR)/soc/,chip.sv io_axil.sv soc_io.sv uart_tx.sv)
export SDC_FILE      = $(ASIC_DIR)/constraint.sdc

# ORFS's LVS deck, its slow netlist clean-up replaced (lvs.py)
export KLAYOUT_LVS_FILE = $(ASIC_DIR)/lvs.py

include $(ASIC_DIR)/chip_clock.mk

# Bytes in each cache: KB kilobytes
KB     ?= 1
ICACHE ?= $(word $(KB),1024 2048 3072 4096)
DCACHE ?= $(ICACHE)
IWAYS  ?= 4
# The instruction cache's early restart and next-line prefetch, 1 or 0
EARLY    ?= 1
PREFETCH ?= 0
export VERILOG_TOP_PARAMS = XLEN 64 EARLY_RESTART $(EARLY) PREFETCH $(PREFETCH) CLK_HZ $(CHIP_CLK_HZ) ICACHE_BYTES $(ICACHE) DCACHE_BYTES $(DCACHE) ICACHE_WAYS $(IWAYS)

# The data arrays are bigger than ORFS's limit for memories made of flip-flops
export SYNTH_MEMORY_MAX_BITS = 65536

# RAMS=1: the caches' arrays as RAM macros (asic/ram: make KB=1
# first), one column of them in the middle of the die (rams_place.tcl),
# each with met4 stripes onto its met3 supply straps (pdn_rams.tcl)
RAMS ?= 0
ifeq ($(RAMS),1)
include $(ASIC_DIR)/ram/shapes.mk
RAM_DIR := $(ASIC_DIR)/build/ram
export VERILOG_DEFINES     += -DCACHE_RAM_MACROS
export ADDITIONAL_LEFS     += $(foreach m,$(RAM_MACROS),$(RAM_DIR)/$(m).lef)
export ADDITIONAL_LIBS     += $(foreach m,$(RAM_MACROS),$(RAM_DIR)/$(m).lib)
export ADDITIONAL_GDS      += $(foreach m,$(RAM_MACROS),$(RAM_DIR)/$(m).gds)
# override: the platform's config, read after this one, sets its own
override export CDL_FILE    = $(RAM_DIR)/sky130hd_rams_$(KB)k.cdl
export RAM_MACRO_NAMES      = $(RAM_MACROS)
export MACRO_PLACEMENT_TCL  = $(ASIC_DIR)/rams_place.tcl
export PDN_TCL              = $(ASIC_DIR)/pdn_rams.tcl
export DIE_AREA            ?= 0 0 1900 1900
export CORE_AREA           ?= 10 10 1890 1890
# the timing repair aims 1.2 ns past the clock: detail routing adds that
# much to long wires that detour around the macros (docs/asic.md, RAM caches)
export SETUP_SLACK_MARGIN  ?= 1.2
# hold repair aims 0.3 ns past: at 8.5 ns the reroute after it left AXI read
# data -> I$ RAM data pins (1.23 ns hold) up to 0.11 ns short
export HOLD_SLACK_MARGIN   ?= 0.3
# looser than the flip-flop build's: at 0.45 one build met 9 ns by 0.10 ns
# and the next, after a small RTL change, missed by 0.27
export PLACE_DENSITY       ?= 0.40
# antenna repair past the route step's own rounds (antenna.tcl)
export POST_DETAIL_ROUTE_TCL = $(ASIC_DIR)/antenna.tcl
else
# Looser than the pipeline's: the arrays' read multiplexers crowd the lowest
# metal, where routing doesn't converge at the platform's density (0.6)
export CORE_UTILIZATION ?= 35
endif
export PLACE_DENSITY    ?= 0.45

# NOMUX4=1: no 4:1 multiplexer cells, whose many pins are hard to reach
ifeq ($(NOMUX4),1)
export DONT_USE_CELLS += sky130_fd_sc_hd__mux4_1 sky130_fd_sc_hd__mux4_2 sky130_fd_sc_hd__mux4_4
endif
# as the pipeline's (config.mk): at 0.5 the RV64 chip once met 10.5 ns and
# once missed by 0.27 ns
export SETUP_SLACK_MARGIN ?= 1.0
