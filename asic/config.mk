# OpenROAD-flow-scripts design config: the pipeline (rtl/riscv.sv) alone, as a
# hard macro in SkyWater SKY130 (sky130hd standard cells). Its memory buses
# are pins; the register file and
# branch predictor's table become flip-flops.

ASIC_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
ROOT_DIR := $(patsubst %/,%,$(dir $(ASIC_DIR)))

export DESIGN_NICKNAME = daedalus
export DESIGN_NAME     = riscv
export PLATFORM        = sky130hd

# The pipeline's sources, minus the simulation top and memories, and the
# caches and the core around them (rtl/core.sv).
export VERILOG_FILES = $(filter-out %/rtl/top.sv %/memory/ram.sv %/rtl/core.sv \
                       $(wildcard $(ROOT_DIR)/rtl/cache/*.sv $(ROOT_DIR)/rtl/bus/*.sv),\
                       $(sort $(wildcard $(ROOT_DIR)/rtl/*.sv $(ROOT_DIR)/rtl/*/*.sv)))
export SDC_FILE      = $(ASIC_DIR)/constraint.sdc
export VERILOG_TOP_PARAMS = XLEN 64

# ORFS's LVS deck, its slow netlist clean-up replaced (lvs.py)
export KLAYOUT_LVS_FILE = $(ASIC_DIR)/lvs.py

export CORE_UTILIZATION = 40

# Timing repair aims 0.5 ns past zero slack: detailed routing takes back
# some that nothing repairs afterwards - about 0.4 ns since the CSRs made the
# core bigger - and with less margin every clock tried missed by about that
# much.
export SETUP_SLACK_MARGIN ?= 0.5
