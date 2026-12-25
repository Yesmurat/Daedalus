# OpenROAD-flow-scripts design config: the pipeline (rtl/core/riscv.sv)
# alone, as a hard macro in SkyWater SKY130 (sky130hd standard cells). Its
# memory buses are pins; the register file and branch predictor's table
# become flip-flops.

HERE     := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
ASIC_DIR := $(patsubst %/,%,$(dir $(HERE)))
ROOT_DIR := $(patsubst %/,%,$(dir $(ASIC_DIR)))

export DESIGN_NICKNAME = daedalus
export DESIGN_NAME     = riscv
export PLATFORM        = sky130hd

# The pipeline's sources, minus the simulation top and memories, and the
# caches and the core around them (rtl/core/core.sv).
export VERILOG_FILES = $(filter-out %/rtl/core/top.sv %/memory/ram.sv %/rtl/core/core.sv \
                       $(wildcard $(ROOT_DIR)/rtl/cache/*.sv $(ROOT_DIR)/rtl/bus/*.sv),\
                       $(sort $(wildcard $(ROOT_DIR)/rtl/*.sv $(ROOT_DIR)/rtl/*/*.sv)))

export SDC_FILE = $(ASIC_DIR)/common/constraint.sdc

export VERILOG_TOP_PARAMS = XLEN 64

# ORFS's LVS deck, its slow netlist clean-up replaced (common/lvs.py)
export KLAYOUT_LVS_FILE = $(ASIC_DIR)/common/lvs.py

export CORE_UTILIZATION = 40

# Timing repair aims 1.0 ns past zero slack: detailed routing takes back
# some that nothing repairs afterwards - 0.4 to 0.7 ns at 64 bits; at 0.5 the
# 9 ns clock missed by 0.17 ns
export SETUP_SLACK_MARGIN ?= 1.0
