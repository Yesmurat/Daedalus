# The SRAM macro probe through OpenROAD-flow-scripts, in Docker (see
# config.mk):
#
#   make        the flow, to the final GDS
#   make drc    KLayout DRC
#   make lvs    KLayout LVS
#
# Results under asic/build/{results,logs,reports}/sky130hd/sram_probe/base/.

ROOT  := $(abspath ../../..)
IMAGE := daedalus-orfs
BUILD := $(ROOT)/asic/build

SRAM    := sky130_sram_1rw1r_128x256_8
LEF_IN  := /OpenROAD-flow-scripts/flow/platforms/sky130ram/$(SRAM)/$(SRAM).lef
LEF_OUT := $(BUILD)/sram_probe/$(SRAM).lef

DOCKER_RUN := docker run --rm --user $(shell id -u):$(shell id -g) -e HOME=/tmp \
              -v $(ROOT):/work -w /OpenROAD-flow-scripts/flow $(IMAGE)

ORFS = $(DOCKER_RUN) bash -c 'source ../env.sh >/dev/null && make \
       DESIGN_CONFIG=/work/asic/studies/sram_probe/config.mk WORK_HOME=/work/asic/build $(1)' \
       > $(BUILD)/sram_probe_$(1).log 2>&1 \
       || { tail -n 30 $(BUILD)/sram_probe_$(1).log; exit 1; }

.PHONY: all drc lvs

all: $(LEF_OUT)
	@$(call ORFS,finish)
	@echo "done: $(BUILD)/results/sky130hd/sram_probe/base/6_final.gds"

drc lvs: $(LEF_OUT)
	@$(call ORFS,$@)
	@tail -n 5 $(BUILD)/sram_probe_$@.log

# The macro's LEF, patched for the power grid (patch_lef.py)
$(LEF_OUT): patch_lef.py
	@mkdir -p $(dir $@)
	@$(DOCKER_RUN) python3 /work/asic/studies/sram_probe/patch_lef.py $(LEF_IN) /work/asic/build/sram_probe/$(SRAM).lef
