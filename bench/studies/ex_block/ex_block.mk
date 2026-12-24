# OpenROAD-flow-scripts design config: EX's loop alone (ex_block.sv) in
# SkyWater SKY130, to time a single-cycle ALU with its forwarding before
# deepening the pipeline around it. Same constraints, utilization and repair
# margin as the pipeline's (asic/pipeline/config.mk). NF, ALUKIND and MULDIV come from
# the environment (run.sh).

export DESIGN_NICKNAME = ex_block
export DESIGN_NAME     = ex_block
export PLATFORM        = sky130hd

export VERILOG_FILES = /work/bench/studies/ex_block/ex_block.sv \
                       /work/bench/studies/ex_block/alu_study.sv \
                       /work/bench/studies/ex_block/prefix_adder.sv \
                       /work/rtl/common/alu.sv /work/rtl/common/branch_unit.sv \
                       /work/rtl/common/multiplier.sv /work/rtl/common/divider.sv
export SDC_FILE      = /work/asic/common/constraint.sdc

NF      ?= 4
ALUKIND ?= 0
MULDIV  ?= 0
export VERILOG_TOP_PARAMS = XLEN 64 NF $(NF) ALUKIND $(ALUKIND) MULDIV $(MULDIV)

export CORE_UTILIZATION = 40
export SETUP_SLACK_MARGIN ?= 1.0
