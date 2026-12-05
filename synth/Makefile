YOSYS     ?= yosys
NEXTPNR   ?= nextpnr-ice40
RTL_DIR   := ../rtl
BUILD_DIR := build
TOP       := riscv

# Synthesizes the core (rtl/riscv.sv and below) only. rtl/top.sv just glues
# it to rtl/memory/imem.sv and dmem.sv, which are simulation models
# ($readmemh/plusarg-loaded, combinational read) rather than hardware - on
# a real target they'd be replaced by block RAM or an external bus.
SIM_ONLY    := $(RTL_DIR)/top.sv $(RTL_DIR)/memory/imem.sv $(RTL_DIR)/memory/dmem.sv
RTL_SOURCES := $(filter-out $(SIM_ONLY),$(wildcard $(RTL_DIR)/*.sv $(RTL_DIR)/*/*.sv))

READ := read_verilog -sv $(RTL_SOURCES); hierarchy -check -top $(TOP)

# Fails the build on combinational loops, multiple/undriven drivers
# (check -assert) or any inferred latch, rather than just logging them.
CHECKS := check -assert; select -assert-none t:\$$_DLATCH*

# Place-and-route (`make pnr`): devices as <nextpnr device flag>:<package>.
# UP5K is the chip on common hobby boards (iCEBreaker, UPduino); HX8K is the
# faster iCE40 family. One fixed seed keeps Fmax comparable commit to commit
# (it moves by roughly +/-10% across seeds). PNR_FREQ only steers the
# timing-driven placer - the achieved Fmax is what's reported, pass or fail.
PNR_DEVICES := up5k:sg48 hx8k:ct256
PNR_SEED    ?= 1
PNR_FREQ    ?= 100

PNR_NAMES   := $(foreach d,$(PNR_DEVICES),$(firstword $(subst :, ,$(d))))
PNR_REPORTS := $(foreach n,$(PNR_NAMES),$(BUILD_DIR)/pnr_$(n).report.json)
package_of   = $(lastword $(subst :, ,$(filter $(1):%,$(PNR_DEVICES))))

# The multiplier's 16x16 partial products go onto the UP5K's DSP blocks
# (SB_MAC16, 8 on the chip; it takes 4). The HX8K has none, so it's
# synthesized separately, its multiplier in logic.
SYNTH_FLAGS_up5k := -dsp
SYNTH_FLAGS_hx8k :=

.PHONY: all pnr clean

all: $(BUILD_DIR)/generic.stat $(BUILD_DIR)/ice40.stat

$(BUILD_DIR):
	@mkdir -p $(BUILD_DIR)

# Technology-independent synthesis: generic gate/flip-flop counts, plus a
# flattened gate-level netlist that `make synth-test` re-runs riscv-tests
# against. The netlist module is renamed so it can sit behind
# sim/netlist_wrapper.sv, which supplies the RESET_VECTOR parameter
# rtl/top.sv expects (synthesis flattens parameters away).
$(BUILD_DIR)/$(TOP)_netlist.v: $(RTL_SOURCES) | $(BUILD_DIR)
	$(YOSYS) -q -l $(BUILD_DIR)/generic.log -p "\
		$(READ); \
		synth -top $(TOP) -flatten; \
		$(CHECKS); \
		tee -q -o $(BUILD_DIR)/generic.stat stat; \
		rename $(TOP) $(TOP)_netlist; \
		write_verilog -noattr $@"

$(BUILD_DIR)/generic.stat: $(BUILD_DIR)/$(TOP)_netlist.v
	@:

# Lattice iCE40 mapping: LUT4 / flip-flop / carry-chain / DSP counts for a
# real FPGA family, as on the UP5K (multiplier on DSP blocks). Area only - no
# place-and-route, so no Fmax.
$(BUILD_DIR)/ice40.stat: $(RTL_SOURCES) | $(BUILD_DIR)
	$(YOSYS) -q -l $(BUILD_DIR)/ice40.log -p "\
		$(READ); \
		synth_ice40 -dsp -top $(TOP); \
		$(CHECKS); \
		tee -q -o $@ stat"

# The core wrapped in pnr_harness.sv, which cuts its 338 I/O bits down to
# four pins so it fits a real package (see that file for what this does and
# doesn't measure).
#
# The P&R recipes are silent: `make pnr` prints only the summary. Full tool
# output is in build/pnr_harness.log and build/pnr_<device>.log, and a
# failed nextpnr run prints the end of its log.
$(BUILD_DIR)/pnr_harness_%.json: pnr_harness.sv $(RTL_SOURCES) | $(BUILD_DIR)
	@$(YOSYS) -q -l $(BUILD_DIR)/pnr_harness_$*.log -p "\
		read_verilog -sv pnr_harness.sv $(RTL_SOURCES); \
		hierarchy -check -top pnr_harness; \
		synth_ice40 $(SYNTH_FLAGS_$*) -top pnr_harness -json $@; \
		$(CHECKS)"

# Built by a pattern rule, so make would otherwise delete them as
# intermediates after P&R - and resynthesize on every `make pnr`.
.SECONDARY: $(foreach n,$(PNR_NAMES),$(BUILD_DIR)/pnr_harness_$(n).json)

$(BUILD_DIR)/pnr_%.report.json: $(BUILD_DIR)/pnr_harness_%.json
	@$(NEXTPNR) --$* --package $(call package_of,$*) --json $< \
		--pcf-allow-unconstrained --freq $(PNR_FREQ) --timing-allow-fail \
		--seed $(PNR_SEED) --report $@ -q -l $(BUILD_DIR)/pnr_$*.log >/dev/null 2>&1 \
		|| { tail -n 20 $(BUILD_DIR)/pnr_$*.log; rm -f $@; exit 1; }

# Prints the summary every time, rebuilt or not.
pnr: $(BUILD_DIR)/pnr.stat
	@cat $<

$(BUILD_DIR)/pnr.stat: $(PNR_REPORTS) ../scripts/pnr_report.py
	@python3 ../scripts/pnr_report.py \
		$(foreach d,$(PNR_DEVICES),$(d)=$(BUILD_DIR)/pnr_$(firstword $(subst :, ,$(d))).report.json) > $@

clean:
	rm -rf $(BUILD_DIR)
