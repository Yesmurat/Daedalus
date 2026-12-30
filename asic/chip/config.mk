# OpenROAD-flow-scripts design config: the chip (soc/chip.sv) - the core, its
# L1 caches and the peripherals - in SkyWater SKY130 (sky130hd standard
# cells), each cache array a RAM macro (asic/ram, made first by asic/Makefile).

HERE     := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
ASIC_DIR := $(patsubst %/,%,$(dir $(HERE)))
ROOT_DIR := $(patsubst %/,%,$(dir $(ASIC_DIR)))

export DESIGN_NICKNAME = daedalus_chip
export DESIGN_NAME     = chip
export PLATFORM        = sky130hd

export VERILOG_FILES = $(filter-out %/rtl/core/top.sv %/memory/ram.sv,\
                       $(sort $(wildcard $(ROOT_DIR)/rtl/*.sv $(ROOT_DIR)/rtl/*/*.sv))) \
                       $(addprefix $(ROOT_DIR)/soc/,chip.sv io_axil.sv soc_io.sv uart_tx.sv)

export SDC_FILE = $(ASIC_DIR)/common/constraint.sdc

# ORFS's LVS deck, its slow netlist clean-up replaced (common/lvs.py)
export KLAYOUT_LVS_FILE = $(ASIC_DIR)/common/lvs.py

include $(HERE)/clock.mk

# Bytes in each cache: KB kilobytes; the data cache 4-way at 2 KB (its
# 1 KB ways the same macros as 1 KB's), else 2-way
KB     ?= 2
ICACHE ?= $(word $(KB),1024 2048 3072 4096)
DCACHE ?= $(ICACHE)
IWAYS  ?= 4
DWAYS  ?= $(word $(KB),2 4 2 2)

# The instruction cache's early restart and next-line prefetch, 1 or 0
EARLY    ?= 1
PREFETCH ?= 0

export VERILOG_TOP_PARAMS = XLEN 64 EARLY_RESTART $(EARLY) PREFETCH $(PREFETCH) CLK_HZ $(CHIP_CLK_HZ) ICACHE_BYTES $(ICACHE) DCACHE_BYTES $(DCACHE) ICACHE_WAYS $(IWAYS) DCACHE_WAYS $(DWAYS)

# ORFS's limit on a memory made of flip-flops (default 4096 bits)
export SYNTH_MEMORY_MAX_BITS = 65536

# The caches' arrays as RAM macros, in a column along the core's left edge or
# a column a side (rams_place.tcl), each with met4 stripes onto its met3 supply
# straps (pdn_rams.tcl)
include $(ASIC_DIR)/ram/shapes.mk

RAM_DIR := $(ASIC_DIR)/build/ram

export VERILOG_DEFINES += -DCACHE_RAM_MACROS
export ADDITIONAL_LEFS += $(foreach m,$(RAM_MACROS),$(RAM_DIR)/$(m).lef)
export ADDITIONAL_LIBS += $(foreach m,$(RAM_MACROS),$(RAM_DIR)/$(m).lib)
export ADDITIONAL_GDS  += $(foreach m,$(RAM_MACROS),$(RAM_DIR)/$(m).gds)

# override: the platform's config, read after this one, sets its own
override export CDL_FILE = $(RAM_DIR)/sky130hd_rams_$(KB)k.cdl

export RAM_MACRO_NAMES     = $(RAM_MACROS)
export MACRO_PLACEMENT_TCL = $(HERE)/rams_place.tcl
export PDN_TCL             = $(HERE)/pdn_rams.tcl

# 2 KB caches' macros take a column a side (1.32 mm tall): wider, for the
# logic between them to keep 1 KB's room
ifeq ($(KB),2)
export DIE_AREA  ?= 0 0 2400 1900
export CORE_AREA ?= 10 10 2390 1890
else
export DIE_AREA  ?= 0 0 1900 1900
export CORE_AREA ?= 10 10 1890 1890
endif

# the timing repair aims 1.2 ns past the clock: detail routing adds that
# much to long wires that detour around the macros (docs/asic.md, The chip)
export SETUP_SLACK_MARGIN ?= 1.2

# hold repair aims 0.3 ns past: at 8.5 ns the reroute after it left AXI read
# data -> I$ RAM data pins (1.23 ns hold) up to 0.11 ns short
export HOLD_SLACK_MARGIN ?= 0.3

# at 0.45 one build met 9 ns by 0.10 ns and the next, after a small RTL
# change, missed by 0.27
export PLACE_DENSITY ?= 0.40

# antenna repair past the route step's own rounds (antenna.tcl)
export POST_DETAIL_ROUTE_TCL = $(HERE)/antenna.tcl
