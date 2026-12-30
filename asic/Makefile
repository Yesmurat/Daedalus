# RTL to GDSII in SkyWater SKY130, with OpenROAD-flow-scripts (ORFS) running
# in Docker: the pipeline alone (pipeline/config.mk), the fast loop; or, with
# DESIGN=chip, the chip - core, caches in RAM macros, peripherals (chip/config.mk,
# soc/chip.sv) - for sign-off. Constraints: common/constraint.sdc.
#
#   make           the whole flow - synthesis, floorplan, placement, clock
#                  tree, routing - to the final GDS, then a summary
#   make drc       KLayout DRC on the final GDS
#   make lvs       KLayout LVS: the GDS against the routed netlist
#   make test      riscv-tests on the routed netlist (gate-level simulation);
#                  the chip's also runs the FreeRTOS demo, and compares cycle
#                  counts with the RTL's
#   make report    the summary again (timing, area, power, DRC/LVS)
#   make power     the chip's power from CoreMark's activity on its routed
#                  netlist, against the flow's default-activity estimate
#                  (DESIGN=chip only)
#   make clean
#
#   CLOCK_PERIOD=<ns>   the clock to close timing at (default 8.5: 117.6
#                       MHz for the pipeline; chip/clock.mk's for the chip)
#
# Needs Docker; the first run builds the image (ORFS plus KLayout, see
# Dockerfile). Results land in build/results/sky130hd/daedalus[_chip]/<variant>/,
# reports and logs next to them; a CLOCK_PERIOD other than the default gets
# its own variant (p<ns>), so runs at different clocks don't overwrite each
# other.

ROOT  := $(abspath ..)
IMAGE := daedalus-orfs
BUILD := build

include chip/clock.mk

DESIGN ?= pipeline
# The chip's instruction-cache features (chip/config.mk); a build without one gets
# its own variant
EARLY    ?= 1
PREFETCH ?= 0
# The chip's caches: KB kilobytes each, every array a RAM macro (asic/ram,
# chip/config.mk); RAMS marks a build with them
override RAMS := $(if $(filter chip,$(DESIGN)),1,0)
KB   ?= 2
include ram/shapes.mk
# TAG=<name>: a variant of that name, for a trial
TAG  ?=

ifeq ($(DESIGN),chip)
NICKNAME       := daedalus_chip
CONFIG         := chip/config.mk
DEFAULT_PERIOD := $(CHIP_PERIOD)
LOG            := $(BUILD)/chip_
else
NICKNAME       := daedalus
CONFIG         := pipeline/config.mk
DEFAULT_PERIOD := 8.5
LOG            := $(BUILD)/
endif

CLOCK_PERIOD ?= $(DEFAULT_PERIOD)
VARIANT      := $(if $(filter $(DEFAULT_PERIOD),$(CLOCK_PERIOD)),base,p$(CLOCK_PERIOD))$(if $(filter 0,$(EARLY)),_noer)$(if $(filter 1,$(PREFETCH)),_pf)$(if $(filter 1,$(RAMS)),_ram$(KB)k)$(if $(TAG),_$(TAG))
RESULTS      := $(BUILD)/results/sky130hd/$(NICKNAME)/$(VARIANT)

# The repo is mounted at /work; ORFS runs as you, not root, so what it
# writes under build/ stays yours.
DOCKER_RUN  = docker run --rm --user $(shell id -u):$(shell id -g) -e HOME=/tmp \
              -e CLOCK_PERIOD=$(CLOCK_PERIOD) -e EARLY=$(EARLY) -e PREFETCH=$(PREFETCH) -e RAMS=$(RAMS) -e KB=$(KB) -e SETUP_SLACK_MARGIN $(DOCKER_ENV) -v $(ROOT):/work \
              -w /OpenROAD-flow-scripts/flow $(IMAGE)
ORFS = $(DOCKER_RUN) bash -c 'source ../env.sh >/dev/null && make DESIGN_CONFIG=/work/asic/$(CONFIG) \
       WORK_HOME=/work/asic/$(BUILD) FLOW_VARIANT=$(VARIANT) $(1)' > $(LOG)$(VARIANT)_$(1).log 2>&1 \
       || { tail -n 30 $(LOG)$(VARIANT)_$(1).log; exit 1; }

REPORT := python3 $(ROOT)/scripts/asic_report.py $(BUILD) $(VARIANT) $(CLOCK_PERIOD) $(NICKNAME)

.PHONY: all drc lvs test report power image clean rams

# The chip's flow reads its RAM macros (asic/ram), made first if they're
# missing or older than their sources
ifeq ($(DESIGN),chip)
RAMS_FIRST := rams
endif

all: image $(RAMS_FIRST) | $(BUILD)
	@$(call ORFS,finish)
	@$(REPORT)

rams: image
	@$(MAKE) --no-print-directory -C ram KB=$(KB)

drc lvs: image $(RAMS_FIRST) | $(BUILD)
	@$(call ORFS,$@)
	@$(REPORT)

report:
	@$(REPORT)

# Gate-level simulation: the routed netlist, with simulation models Yosys
# builds from the standard cells' Liberty file, in the same testbench as
# `make test` at the top level (sim/, as `make synth-test` does with the
# generic Yosys netlist). Every riscv-test must pass. The clock tree's dummy
# loads leave outputs unconnected on purpose, hence -Wno-PINMISSING.
LIBERTY := platforms/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
ifeq ($(DESIGN),chip)
NETLIST := $(BUILD)/chip_netlist_$(VARIANT).v
TOPCMD  := hierarchy -top chip
else
NETLIST := $(BUILD)/riscv_netlist_$(VARIANT).v
TOPCMD  := hierarchy -top riscv; rename riscv riscv_netlist
endif

# The chip's macros are cache_ram's model (sim/ram/ram_models.sv),
# which sim/ram checks each macro's netlist against.
$(NETLIST): $(RESULTS)/6_final.v
	@$(DOCKER_RUN) bash -c 'source ../env.sh >/dev/null && yosys -q -l /work/asic/$(BUILD)/gls_$(VARIANT).log -p "\
		read_liberty -ignore_miss_func $(LIBERTY); \
		$(if $(filter 1,$(RAMS)),$(foreach m,$(RAM_MACROS),read_liberty -lib /work/asic/build/ram/$(m).lib;)) \
		read_verilog /work/asic/$<; $(TOPCMD); \
		write_verilog -noattr /work/asic/$@"'
ifeq ($(RAMS),1)
	@cat $(ROOT)/sim/ram/ram_models.sv $(ROOT)/rtl/cache/cache_ram.sv >> $@
endif

# The chip's netlist runs in the chip's testbench: riscv-tests and the
# FreeRTOS demo, main memory outside (make chip-run at the top level)
ifeq ($(DESIGN),chip)

test: $(NETLIST)
	@$(MAKE) --no-print-directory -s -C $(ROOT)/sim chip NETLIST_CHIP=$(abspath $(NETLIST)) \
		CHIP_BUILD_DIR=obj_dir_chip_gate >$(BUILD)/chip_gls_build.log 2>&1 \
		|| { tail -n 20 $(BUILD)/chip_gls_build.log; exit 1; }
	@$(MAKE) --no-print-directory -C $(ROOT) chip-run chip-compare CHIP_SIM=sim/obj_dir_chip_gate/Vchip_top CHIP_KB=$(KB)

else

test: $(NETLIST)
	@$(MAKE) --no-print-directory -s -C $(ROOT) tests >/dev/null
	@$(MAKE) --no-print-directory -s -C $(ROOT)/sim synth NETLIST=$(abspath $(NETLIST)) \
		SYNTH_BUILD_DIR=obj_dir_asic NETLIST_VFLAGS=-Wno-PINMISSING >$(BUILD)/gls_build.log 2>&1 \
		|| { tail -n 20 $(BUILD)/gls_build.log; exit 1; }
	@cd $(ROOT) && fail=0; \
	for t in $$($(MAKE) --no-print-directory -s print-tests); do \
		sim/obj_dir_asic/Vtop +TESTNAME=$$t +MEM=tests/build/$$t.hex || fail=1; \
	done; exit $$fail

endif

# Power from activity: the routed netlist runs CoreMark in the chip's
# testbench (sim/chip_main.cpp), recording how often every net toggles over
# POWER_CYCLES cycles from cycle POWER_START (a SAIF file), and OpenROAD
# reports the power with those rates (chip/power.tcl). The RAM macros' cells are
# their models in simulation, and their timing models carry no power: they
# are left out, as in the flow's report.
POWER_START  ?= 300000
POWER_CYCLES ?= 100000
POWER_SAIF   := $(BUILD)/power_$(VARIANT).saif

ifeq ($(DESIGN),chip)
power: DOCKER_ENV = -e SAIF=/work/asic/$(POWER_SAIF) -e SAIF_SCOPE=TOP/chip_top/dut
power: $(POWER_SAIF) image
	@$(DOCKER_RUN) bash -c 'source ../env.sh >/dev/null && make DESIGN_CONFIG=/work/asic/$(CONFIG) \
		WORK_HOME=/work/asic/$(BUILD) FLOW_VARIANT=$(VARIANT) run RUN_SCRIPT=/work/asic/chip/power.tcl \
		RUN_LOG_NAME_STEM=power' > $(LOG)$(VARIANT)_power.log 2>&1 || { tail -n 30 $(LOG)$(VARIANT)_power.log; exit 1; }
	@sed -n '/^== /,/^Total/p' $(LOG)$(VARIANT)_power.log | grep -E '^==|^Annotated|^Group|^Sequential|^Combinational|^Clock|^Total'

$(POWER_SAIF): $(NETLIST)
	@$(MAKE) --no-print-directory -s -C $(ROOT)/bench build/coremark.hex
	@$(MAKE) --no-print-directory -s -C $(ROOT)/sim chip NETLIST_CHIP=$(abspath $(NETLIST)) \
		CHIP_BUILD_DIR=obj_dir_chip_power CHIP_VFLAGS="--trace-saif --trace-underscore" \
		>$(BUILD)/chip_power_build.log 2>&1 || { tail -n 20 $(BUILD)/chip_power_build.log; exit 1; }
	@$(ROOT)/sim/obj_dir_chip_power/Vchip_top +verilator+seed+1 +verilator+rand+reset+2 +UART \
		+TESTNAME=coremark +MEM=$(ROOT)/bench/build/coremark.hex +MAX_CYCLES=$$(( $(POWER_START) + $(POWER_CYCLES) + 1 )) \
		+SAIF=$(POWER_SAIF).tmp +SAIF_START=$(POWER_START) +SAIF_CYCLES=$(POWER_CYCLES) | tail -n 1
	@mv $(POWER_SAIF).tmp $(POWER_SAIF)
else
power:
	@echo "make power: DESIGN=chip only (the pipeline's netlist has no CoreMark testbench)"; exit 1
endif

image:
	@docker image inspect $(IMAGE) >/dev/null 2>&1 || docker build -q -t $(IMAGE) .

$(BUILD):
	@mkdir -p $(BUILD)

clean:
	rm -rf $(BUILD) $(ROOT)/sim/obj_dir_asic $(ROOT)/sim/obj_dir_chip_gate $(ROOT)/sim/obj_dir_chip_power
