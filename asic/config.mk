# OpenROAD-flow-scripts design config: the core (rtl/riscv.sv) alone, as a
# hard macro in SkyWater SKY130 (sky130hd standard cells). Its memory buses
# are pins, as in the FPGA place-and-route harness; the register file and
# branch predictor's table become flip-flops.

ASIC_DIR := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
ROOT_DIR := $(patsubst %/,%,$(dir $(ASIC_DIR)))

export DESIGN_NICKNAME = daedalus
export DESIGN_NAME     = riscv
export PLATFORM        = sky130hd

# The core's sources, minus the simulation top and memories.
export VERILOG_FILES = $(filter-out %/rtl/top.sv %/memory/imem.sv %/memory/dmem.sv,\
                       $(sort $(wildcard $(ROOT_DIR)/rtl/*.sv $(ROOT_DIR)/rtl/*/*.sv)))
export SDC_FILE      = $(ASIC_DIR)/constraint.sdc

export CORE_UTILIZATION = 40

# Timing repair aims 0.25 ns past zero slack: detailed routing takes back a
# few tens of picoseconds that nothing repairs afterwards, and without the
# margin every clock tried missed by about that much. (0.15 stopped being
# enough with the memory-stall support: -0.06 ns at 7.8.)
export SETUP_SLACK_MARGIN = 0.25
