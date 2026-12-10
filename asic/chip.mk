# OpenROAD-flow-scripts design config: the chip (soc/chip.sv) - the core, its
# L1 caches and the peripherals - in SkyWater SKY130 (sky130hd standard
# cells). The caches' arrays are flip-flops, like the register file.

ASIC_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
ROOT_DIR := $(patsubst %/,%,$(dir $(ASIC_DIR)))

# XLEN=64 (from asic/Makefile): the RV64 chip, its results under
# daedalus_chip64
XLEN ?= 32

export DESIGN_NICKNAME = daedalus_chip$(filter 64,$(XLEN))
export DESIGN_NAME     = chip
export PLATFORM        = sky130hd

export VERILOG_FILES = $(filter-out %/rtl/top.sv %/memory/ram.sv,\
                       $(sort $(wildcard $(ROOT_DIR)/rtl/*.sv $(ROOT_DIR)/rtl/*/*.sv))) \
                       $(addprefix $(ROOT_DIR)/soc/,chip.sv io_axil.sv soc_io.sv uart_tx.sv)
export SDC_FILE      = $(ASIC_DIR)/constraint.sdc

# ORFS's LVS deck, its slow netlist clean-up replaced (lvs.py)
export KLAYOUT_LVS_FILE = $(ASIC_DIR)/lvs.py

include $(ASIC_DIR)/chip_clock.mk

# Bytes in each cache
ICACHE ?= 1024
DCACHE ?= 1024
IWAYS  ?= 4
# The instruction cache's early restart and next-line prefetch, 1 or 0
EARLY    ?= 1
PREFETCH ?= 1
export VERILOG_TOP_PARAMS = XLEN $(XLEN) EARLY_RESTART $(EARLY) PREFETCH $(PREFETCH) CLK_HZ $(CHIP_CLK_HZ) ICACHE_BYTES $(ICACHE) DCACHE_BYTES $(DCACHE) ICACHE_WAYS $(IWAYS)

# The data arrays are bigger than ORFS's limit for memories made of flip-flops
export SYNTH_MEMORY_MAX_BITS = 65536

# Looser than the pipeline's: the arrays' read multiplexers crowd the lowest
# metal, where routing doesn't converge at the platform's density (0.6)
export CORE_UTILIZATION ?= 35
export PLACE_DENSITY    ?= 0.45

# NOMUX4=1: no 4:1 multiplexer cells, whose many pins are hard to reach
ifeq ($(NOMUX4),1)
export DONT_USE_CELLS += sky130_fd_sc_hd__mux4_1 sky130_fd_sc_hd__mux4_2 sky130_fd_sc_hd__mux4_4
endif
export SETUP_SLACK_MARGIN ?= 0.5
