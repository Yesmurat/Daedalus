# OpenROAD-flow-scripts design config: the chip (soc/chip.sv) - the core, its
# L1 caches and the peripherals - in SkyWater SKY130 (sky130hd standard
# cells). The caches' arrays are flip-flops, like the register file.

ASIC_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
ROOT_DIR := $(patsubst %/,%,$(dir $(ASIC_DIR)))

export DESIGN_NICKNAME = daedalus_chip
export DESIGN_NAME     = chip
export PLATFORM        = sky130hd

export VERILOG_FILES = $(filter-out %/rtl/top.sv %/memory/ram.sv,\
                       $(sort $(wildcard $(ROOT_DIR)/rtl/*.sv $(ROOT_DIR)/rtl/*/*.sv))) \
                       $(addprefix $(ROOT_DIR)/soc/,chip.sv io_axil.sv soc_io.sv uart_tx.sv)
export SDC_FILE      = $(ASIC_DIR)/constraint.sdc

include $(ASIC_DIR)/chip_clock.mk

# Bytes in each cache
ICACHE ?= 1024
DCACHE ?= 1024
export VERILOG_TOP_PARAMS = CLK_HZ $(CHIP_CLK_HZ) ICACHE_BYTES $(ICACHE) DCACHE_BYTES $(DCACHE)

# The data arrays are bigger than ORFS's limit for memories made of flip-flops
export SYNTH_MEMORY_MAX_BITS = 65536

export CORE_UTILIZATION ?= 40
export SETUP_SLACK_MARGIN ?= 0.5
