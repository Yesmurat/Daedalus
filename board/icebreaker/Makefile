# iCEBreaker build of the SoC (soc/) running the demo firmware (soc/sw/).
#
#   make              bitstream: build/icebreaker.bin (flash it with iceprog)
#   make sim          simulate the board build (RTL) in Verilator
#   make netlist-sim  the same simulation on the synthesized iCE40 netlist
#
# Like `make pnr`, the tool steps are quiet: full output goes to build/*.log,
# and a failing step prints the end of its log.

YOSYS        ?= yosys
NEXTPNR      ?= nextpnr-ice40
ICEPACK      ?= icepack
VERILATOR    ?= verilator
RISCV_PREFIX ?= riscv64-unknown-elf-

# Yosys's data directory, for its iCE40 cell simulation models: next to its
# binary, as installed by apt or the OSS CAD Suite.
YOSYS_DATDIR ?= $(abspath $(dir $(shell command -v $(YOSYS)))/../share/yosys)

BUILD := build
ROOT  := ../..

# The core minus its simulation top (rtl/top.sv), the SoC, and this board's
# top (icebreaker_top.sv). rtl/memory/{imem,dmem}.sv are real block RAM here.
CORE_SOURCES := $(filter-out $(ROOT)/rtl/top.sv,$(wildcard $(ROOT)/rtl/*.sv $(ROOT)/rtl/*/*.sv))
SOURCES      := icebreaker_top.sv $(wildcard $(ROOT)/soc/*.sv) $(CORE_SOURCES)

# Firmware. DMEM_ORIGIN, where its data starts, must match soc/sw/link.ld.
SW_DIR      := $(ROOT)/soc/sw
SW_SOURCES  := $(SW_DIR)/crt0.S $(SW_DIR)/main.c
SW_DEPS     := $(SW_SOURCES) $(SW_DIR)/soc.h $(SW_DIR)/link.ld
DMEM_ORIGIN := 80010010
MEM_IMAGES  := $(BUILD)/imem.hex $(BUILD)/dmem.hex

PNR_SEED ?= 1

# Simulation: the core clock rate, which the testbench keeps time and
# decodes the UART by. Must match the PLL settings in icebreaker_top.sv -
# the sims fail otherwise. (The bitstream build takes the rate from those
# settings alone.) The PLL itself is simulated by pll_model.sv.
CLK_HZ := 16875000
SIM_MODEL := pll_model.sv

.PHONY: all sim netlist-sim clean

all: $(BUILD)/icebreaker.bin
	@cat $(BUILD)/icebreaker.stat
	@echo "Bitstream: board/icebreaker/$(BUILD)/icebreaker.bin"

$(BUILD):
	@mkdir -p $(BUILD)

# --- Firmware -> memory images ------------------------------------------
$(BUILD)/demo.elf: $(SW_DEPS) | $(BUILD)
	@$(RISCV_PREFIX)gcc -march=rv32im -mabi=ilp32 -Os -ffreestanding \
		-nostdlib -nostartfiles -Wall -Wextra -Werror \
		-T $(SW_DIR)/link.ld -o $@ $(SW_SOURCES)

$(BUILD)/imem.hex: $(BUILD)/demo.elf
	@python3 $(ROOT)/scripts/elf2hex.py $< $(BUILD)/imem.hex $(BUILD)/dmem.hex $(DMEM_ORIGIN)

$(BUILD)/dmem.hex: $(BUILD)/imem.hex
	@:

# --- Bitstream ----------------------------------------------------------
# The memory images are baked into block RAM at synthesis (imem/dmem's
# INIT_FILE), so changing the firmware means resynthesizing.
$(BUILD)/icebreaker.json: $(SOURCES) $(MEM_IMAGES) | $(BUILD)
	@$(YOSYS) -q -l $(BUILD)/yosys.log -p "\
		read_verilog -sv $(SOURCES); \
		synth_ice40 -dsp -top icebreaker_top -json $@; \
		check -assert; select -assert-none t:\$$_DLATCH*" >/dev/null 2>&1 \
		|| { tail -n 20 $(BUILD)/yosys.log; rm -f $@; exit 1; }

$(BUILD)/icebreaker.asc: $(BUILD)/icebreaker.json icebreaker.pcf
	@$(NEXTPNR) --up5k --package sg48 --json $< --pcf icebreaker.pcf \
		--seed $(PNR_SEED) --asc $@ \
		--report $(BUILD)/icebreaker.report.json -q -l $(BUILD)/nextpnr.log >/dev/null 2>&1 \
		|| { tail -n 20 $(BUILD)/nextpnr.log; rm -f $@; exit 1; }

$(BUILD)/icebreaker.bin: $(BUILD)/icebreaker.asc $(ROOT)/scripts/pnr_report.py
	@$(ICEPACK) $< $@
	@python3 $(ROOT)/scripts/pnr_report.py up5k:sg48=$(BUILD)/icebreaker.report.json \
		> $(BUILD)/icebreaker.stat

# --- Simulation ---------------------------------------------------------
$(BUILD)/sim/Vicebreaker_top: $(SOURCES) $(SIM_MODEL) sim_main.cpp Makefile | $(BUILD)
	@$(VERILATOR) --cc --exe --build --trace -Wall -Wno-UNUSEDSIGNAL \
		--top-module icebreaker_top -Mdir $(BUILD)/sim -CFLAGS -DCLK_HZ=$(CLK_HZ) \
		$(SIM_MODEL) $(SOURCES) --exe $(CURDIR)/sim_main.cpp -o Vicebreaker_top > $(BUILD)/sim.log 2>&1 \
		|| { tail -n 20 $(BUILD)/sim.log; exit 1; }

sim: $(BUILD)/sim/Vicebreaker_top $(MEM_IMAGES)
	@$(BUILD)/sim/Vicebreaker_top

# --- Post-synthesis simulation -------------------------------------------
# The same testbench on Yosys's synthesized iCE40 netlist - the LUTs, flops
# and block RAMs (firmware baked in) that nextpnr places - using Yosys's own
# cell models. Slow (a few minutes), but it checks what the bitstream is
# built from rather than the RTL.
#
# The PLL is the model again (pll_model.sv): the netlist instantiates the
# real cell, which Yosys's library only has as an empty black box. The model
# is listed first, so Verilator takes it and ignores the library's
# declaration (MODDUP).
#
# UNOPTFLAT is waived: Verilator takes the cell models' vectors whole and
# sees loops through the carry chains that aren't there bit by bit (the
# synthesis step's `check -assert` fails on real ones).
#
# Two workarounds: internal names get short generated ones, since Verilator
# hits an internal error on the longest flattened ones; and the cell models'
# default input values are turned off (NO_ICE40_DEFAULT_ASSIGNMENTS), since
# Verilator otherwise drives them onto the connected nets - pinning BTN_N
# low, i.e. holding reset. The netlist ties every cell input explicitly.
$(BUILD)/icebreaker_netlist.v: $(BUILD)/icebreaker.json
	@$(YOSYS) -q -p "read_json $<; rename -hide w:* x:* %d; rename -hide c:*; \
		rename -enumerate; write_verilog -noattr $@"

$(BUILD)/netsim/Vicebreaker_top: $(BUILD)/icebreaker_netlist.v $(SIM_MODEL) sim_main.cpp Makefile
	@$(VERILATOR) --cc --exe --build --trace --no-timing -Wno-lint -Wno-style -Wno-TIMESCALEMOD \
		-Wno-MODDUP -Wno-UNOPTFLAT +define+NO_ICE40_DEFAULT_ASSIGNMENTS --top-module icebreaker_top \
		-Mdir $(BUILD)/netsim -CFLAGS -DCLK_HZ=$(CLK_HZ) \
		$(SIM_MODEL) $< $(YOSYS_DATDIR)/ice40/cells_sim.v --exe $(CURDIR)/sim_main.cpp -o Vicebreaker_top \
		> $(BUILD)/netsim.log 2>&1 || { tail -n 20 $(BUILD)/netsim.log; exit 1; }

netlist-sim: $(BUILD)/netsim/Vicebreaker_top
	@$(BUILD)/netsim/Vicebreaker_top

clean:
	rm -rf $(BUILD)
