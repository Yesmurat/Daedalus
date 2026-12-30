# The caches' RAMs as hard macros (Phase 8): OpenROAD's generate_ram builds
# each from standard cells (gen.tcl), timing.tcl times it on its extracted
# parasitics and writes its model, KLayout writes its GDS; then DRC and LVS
# on it alone, before the chip uses it. In Docker, as the rest of asic/.
#
#   make KB=2      the chip's macros, 2 KB caches (or KB=1, KB=4)
#   make check ...         and DRC and LVS on each
#
# Results in asic/build/ram/<macro>.{v,lef,lib,gds,cdl,...}; a macro is
# ram_<words>x<bits>m<mask>, the shape rtl/cache/cache_ram.sv instantiates.

ROOT  := $(abspath ../..)
IMAGE := daedalus-orfs
OUT   := $(ROOT)/asic/build/ram
WORK  := /work/asic/build/ram

KB ?= 2

# seconds, for each macro's LVS: KLayout's compare can run for hours on a
# symmetric array that doesn't match
LVS_TIMEOUT ?= 3600

include shapes.mk

ifeq ($(SHAPES),)
$(error no macro shapes for KB=$(KB))
endif

name   = $(call ram_name,$(1))
MACROS := $(RAM_MACROS)

DOCKER := docker run --rm --user $(shell id -u):$(shell id -g) -e HOME=/tmp -v $(ROOT):/work $(IMAGE) bash -c
ENV    := source /OpenROAD-flow-scripts/env.sh >/dev/null
FLOW   := /OpenROAD-flow-scripts/flow
PLAT   := $(FLOW)/platforms/sky130hd

.PHONY: all check cdl clean

all: $(foreach m,$(MACROS),$(OUT)/$(m).lib $(OUT)/$(m).gds) $(OUT)/sky130hd_rams_$(KB)k.cdl
check: $(foreach m,$(MACROS),$(OUT)/$(m).drc $(OUT)/$(m).lvs)

# The cells' CDL and the macros', for the chip's LVS netlist (chip/config.mk's CDL_FILE)
cdl: $(OUT)/sky130hd_rams_$(KB)k.cdl

$(OUT)/sky130hd_rams_$(KB)k.cdl: $(foreach m,$(MACROS),$(OUT)/$(m).def) | $(OUT)
	@$(DOCKER) 'cat $(PLAT)/cdl/sky130hd.cdl' > $@.tmp
	@cat $(foreach m,$(MACROS),$(OUT)/$(m).cdl) >> $@.tmp && mv $@.tmp $@

$(OUT):
	@mkdir -p $(OUT)

# generate, place and route (gen.tcl, then route.tcl in a fresh process);
# the netlist, layout, abstract, LVS netlist and parasitics; then the pin
# vias the router leaves too close (fix_vias.py), and no signal on met4
define macro
$(OUT)/$(call name,$(1)).def: gen.tcl route.tcl fix_vias.py $(OUT)/cells/cells.lef | $(OUT)
	@echo "generating $(call name,$(1))"
	@$(DOCKER) '$(ENV); export NAME=$(call name,$(1)) WORDS=$(word 1,$(subst :, ,$(1))) BITS=$(word 2,$(subst :, ,$(1))) \
		MASK=$(word 3,$(subst :, ,$(1))) FOLDS=1 OUT=$(WORK); openroad -no_splash -exit /work/asic/ram/gen.tcl && \
		openroad -no_splash -exit /work/asic/ram/route.tcl' \
		> $(OUT)/$(call name,$(1)).log 2>&1 || { tail -n 20 $(OUT)/$(call name,$(1)).log; exit 1; }
	@python3 fix_vias.py $(OUT)/cells/cells.lef $$@ $$@.fixed >> $(OUT)/$(call name,$(1)).log || { rm -f $$@; tail -n 5 $(OUT)/$(call name,$(1)).log; exit 1; }
	@mv $$@.fixed $$@
	@if awk '/^NETS/{n=1} /^END NETS/{n=0} n && / met4 /' $$@ | grep -q .; then \
		echo "$(call name,$(1)): a signal wire on met4, under the chip's stripes"; rm -f $$@; exit 1; fi
endef

$(foreach s,$(SHAPES),$(eval $(call macro,$(s))))

# the cells' LEF, for fix_vias.py; in a folder of its own, as KLayout's DEF
# reader takes every LEF next to the DEF
$(OUT)/cells/cells.lef: | $(OUT)
	@mkdir -p $(OUT)/cells
	@$(DOCKER) 'cat $(PLAT)/lef/sky130_fd_sc_hd_merged.lef' > $@

# its timing model
$(OUT)/%.lib: $(OUT)/%.def timing.tcl
	@$(DOCKER) '$(ENV); NAME=$* OUT=$(WORK) openroad -no_splash -exit /work/asic/ram/timing.tcl' \
		> $(OUT)/$*.sta.log 2>&1 || { tail -n 20 $(OUT)/$*.sta.log; exit 1; }
	@grep -A1 "^== clock to Q" $(OUT)/$*.sta.log >/dev/null

# the layout as GDS: the DEF with the cells' GDS (as ORFS's final merge does),
# its nets' names as labels, for LVS, and metal on its pins (label_nets.py)
$(OUT)/klayout.lyt: | $(OUT)
	@$(DOCKER) '$(ENV); sed "s#<lef-files>.*</lef-files>#<lef-files>$(PLAT)/lef/sky130_fd_sc_hd.tlef</lef-files><lef-files>$(PLAT)/lef/sky130_fd_sc_hd_merged.lef</lef-files>#" \
		$(PLAT)/sky130hd.lyt > $(WORK)/klayout.lyt'

$(OUT)/%.gds: $(OUT)/%.def $(OUT)/klayout.lyt label_nets.py
	@$(DOCKER) '$(ENV); cd $(FLOW) && python3 util/def2stream.py --design-name=$* --in-def=$(WORK)/$*.def \
		--in-files="$$(ls $(PLAT)/gds/*.gds | tr "\n" " ")" --out-file=$(WORK)/$*.gds --tech-file=$(WORK)/klayout.lyt --layer-map=' \
		> $(OUT)/$*.gds.log 2>&1 || { tail -n 20 $(OUT)/$*.gds.log; exit 1; }
	@$(DOCKER) '$(ENV); python3 /work/asic/ram/label_nets.py $(WORK)/$*.def $(WORK)/$*.gds $* $(WORK)/$*.lef' \
		>> $(OUT)/$*.gds.log 2>&1 || { tail -n 20 $(OUT)/$*.gds.log; exit 1; }

# DRC (ORFS's sky130hd deck) and LVS (asic/common/lvs.py) on the macro alone
$(OUT)/%.drc: $(OUT)/%.gds
	@$(DOCKER) '$(ENV); cd $(FLOW) && python3 util/klayout_drc.py --deck=$(PLAT)/drc/sky130hd_drc.py \
		--in-gds=$(WORK)/$*.gds --report-file=$(WORK)/$*.lyrdb' > $(OUT)/$*.drc.log 2>&1 || { tail -n 20 $(OUT)/$*.drc.log; exit 1; }
	@n=$$(grep -c "<value>" $(OUT)/$*.lyrdb); echo "$* DRC: $$n violations" | tee $@; [ $$n -eq 0 ]

$(OUT)/%.lvs: $(OUT)/%.gds
	@cat $(OUT)/$*.cdl $(ROOT)/asic/build/ram/sky130hd.cdl > $(OUT)/$*.concat.cdl 2>/dev/null || \
		{ $(DOCKER) 'cat $(PLAT)/cdl/sky130hd.cdl' > $(OUT)/sky130hd.cdl; cat $(OUT)/$*.cdl $(OUT)/sky130hd.cdl > $(OUT)/$*.concat.cdl; }
	@$(DOCKER) '$(ENV); cd $(FLOW) && timeout $(LVS_TIMEOUT) python3 util/klayout_lvs.py --deck=/work/asic/common/lvs.py --in-gds=$(WORK)/$*.gds \
		--cdl-file=$(WORK)/$*.concat.cdl --top-cell=$* --report-file=$(WORK)/$*.lvsdb' > $(OUT)/$*.lvs.log 2>&1 \
		|| { tail -n 20 $(OUT)/$*.lvs.log; exit 1; }
	@if grep -q "Netlists match" $(OUT)/$*.lvs.log; then echo "$* LVS: match" | tee $@; else echo "$* LVS: MISMATCH"; exit 1; fi

clean:
	rm -rf $(OUT)
