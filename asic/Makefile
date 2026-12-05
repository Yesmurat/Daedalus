# RTL to GDSII for the core in SkyWater SKY130, with OpenROAD-flow-scripts
# (ORFS) running in Docker - see config.mk and constraint.sdc.
#
#   make           the whole flow - synthesis, floorplan, placement, clock
#                  tree, routing - to the final GDS, then a summary
#   make drc       KLayout DRC on the final GDS
#   make lvs       KLayout LVS: the GDS against the routed netlist
#   make test      riscv-tests on the routed netlist (gate-level simulation)
#   make report    the summary again (timing, area, power, DRC/LVS)
#   make clean
#
#   CLOCK_PERIOD=<ns>   the clock to close timing at (default 7.8: 128 MHz)
#
# Needs Docker; the first run builds the image (ORFS plus KLayout, see
# Dockerfile). Results land in build/results/sky130hd/daedalus/<variant>/,
# reports and logs next to them; a CLOCK_PERIOD other than the default gets
# its own variant (p<ns>), so runs at different clocks don't overwrite each
# other.

ROOT  := $(abspath ..)
IMAGE := daedalus-orfs
BUILD := build

DEFAULT_PERIOD := 7.8
CLOCK_PERIOD   ?= $(DEFAULT_PERIOD)
VARIANT        := $(if $(filter $(DEFAULT_PERIOD),$(CLOCK_PERIOD)),base,p$(CLOCK_PERIOD))
RESULTS      := $(BUILD)/results/sky130hd/daedalus/$(VARIANT)

# The repo is mounted at /work; ORFS runs as you, not root, so what it
# writes under build/ stays yours.
DOCKER_RUN := docker run --rm --user $(shell id -u):$(shell id -g) -e HOME=/tmp \
              -e CLOCK_PERIOD=$(CLOCK_PERIOD) -v $(ROOT):/work \
              -w /OpenROAD-flow-scripts/flow $(IMAGE)
ORFS = $(DOCKER_RUN) bash -c 'source ../env.sh >/dev/null && make DESIGN_CONFIG=/work/asic/config.mk \
       WORK_HOME=/work/asic/$(BUILD) FLOW_VARIANT=$(VARIANT) $(1)' > $(BUILD)/$(VARIANT)_$(1).log 2>&1 \
       || { tail -n 30 $(BUILD)/$(VARIANT)_$(1).log; exit 1; }

REPORT := python3 $(ROOT)/scripts/asic_report.py $(BUILD) $(VARIANT) $(CLOCK_PERIOD)

.PHONY: all drc lvs test report image clean

all: image | $(BUILD)
	@$(call ORFS,finish)
	@$(REPORT)

drc lvs: image | $(BUILD)
	@$(call ORFS,$@)
	@$(REPORT)

report:
	@$(REPORT)

# Gate-level simulation: the routed netlist, with simulation models Yosys
# builds from the standard cells' Liberty file, in the same testbench as
# `make test` at the top level (sim/, as `make synth-test` does with the
# FPGA flow's netlist). Every riscv-test must pass. The clock tree's dummy
# loads leave outputs unconnected on purpose, hence -Wno-PINMISSING.
LIBERTY := platforms/sky130hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
NETLIST := $(BUILD)/riscv_netlist_$(VARIANT).v

$(NETLIST): $(RESULTS)/6_final.v
	@$(DOCKER_RUN) bash -c 'source ../env.sh >/dev/null && yosys -q -l /work/asic/$(BUILD)/gls_$(VARIANT).log -p "\
		read_liberty -ignore_miss_func $(LIBERTY); \
		read_verilog /work/asic/$<; hierarchy -top riscv; rename riscv riscv_netlist; \
		write_verilog -noattr /work/asic/$@"'

test: $(NETLIST)
	@$(MAKE) --no-print-directory -s -C $(ROOT) tests >/dev/null
	@$(MAKE) --no-print-directory -s -C $(ROOT)/sim synth NETLIST=$(abspath $(NETLIST)) \
		SYNTH_BUILD_DIR=obj_dir_asic NETLIST_VFLAGS=-Wno-PINMISSING >$(BUILD)/gls_build.log 2>&1 \
		|| { tail -n 20 $(BUILD)/gls_build.log; exit 1; }
	@cd $(ROOT) && fail=0; \
	for t in $$(ls tests/riscv-tests/isa/rv32ui/*.S tests/riscv-tests/isa/rv32um/*.S | xargs -n1 basename | sed 's/\.S$$//'); do \
	  sim/obj_dir_asic/Vtop +TESTNAME=$$t +IMEM=tests/build/$$t.imem.hex +DMEM=tests/build/$$t.dmem.hex || fail=1; \
	done; exit $$fail

image:
	@docker image inspect $(IMAGE) >/dev/null 2>&1 || docker build -q -t $(IMAGE) .

$(BUILD):
	@mkdir -p $(BUILD)

clean:
	rm -rf $(BUILD) $(ROOT)/sim/obj_dir_asic
