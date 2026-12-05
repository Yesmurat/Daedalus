# Formal verification of the core with riscv-formal (vendor/riscv-formal),
# driven by SymbiYosys (vendor/sby) and ABC's bmc3 engine, which ships with
# Yosys.
#
#   make            generate and run every check, then print a summary
#   make list       list the checks
#   make check C=<check>   run one, e.g. make check C=insn_add_ch0
#   make trace C=<check>   after it fails: its counterexample as a waveform
#
# Each check runs in build/rf/cores/daedalus/checks/<check>/, with its log
# there.

ROOT  := ..
BUILD := build

RISCV_FORMAL := $(abspath $(ROOT)/vendor/riscv-formal)
SBY_SRC      := $(abspath $(ROOT)/vendor/sby/sbysrc)

# riscv-formal's check generator expects to run in <its tree>/cores/<core>/
# - so a tree of our own, linking to its checks and instruction specs.
TREE   := $(BUILD)/rf
CORE   := $(TREE)/cores/daedalus
CHECKS := $(CORE)/checks

# The core's sources, minus the simulation top and memories.
RTL := $(filter-out %/rtl/top.sv %/memory/imem.sv %/memory/dmem.sv,\
       $(abspath $(wildcard $(ROOT)/rtl/*.sv $(ROOT)/rtl/*/*.sv)))

JOBS ?= $(shell nproc)

# When a check fails, sby can replay the counterexample through an SMT
# solver to write a waveform. The usual one, Yices, isn't packaged for
# Ubuntu, and Z3 takes far too long at it, so by default it doesn't: `make
# trace` gets the waveform from Yosys's simulator instead.
AIGSMT ?= none

# The generated makefile calls `sby`: the vendored one, pinned to match
# Yosys 0.33, runs straight from its source tree.
export PATH := $(abspath $(BUILD)/bin):$(PATH)

.PHONY: all list check trace clean

all: $(CHECKS)/makefile
	@$(MAKE) --no-print-directory -k -j$(JOBS) -C $(CHECKS) all >/dev/null 2>&1; \
	pass=0; fail=0; \
	for d in $$(cd $(CHECKS) && ls -d */ | tr -d /); do \
	  st=$$(cut -d' ' -f1 $(CHECKS)/$$d/status 2>/dev/null || echo ERROR); \
	  secs=$$(cut -d' ' -f3 $(CHECKS)/$$d/status 2>/dev/null); \
	  printf "%-24s %-6s %5ss\n" $$d $$st "$$secs"; \
	  if [ "$$st" = PASS ]; then pass=$$((pass+1)); else fail=$$((fail+1)); fi; \
	done; \
	echo "$$pass passed, $$fail failed"; \
	[ $$fail -eq 0 ]

list: $(CHECKS)/makefile
	@sed -n 's/^all: //p' $(CHECKS)/makefile | tr ' ' '\n'

$(BUILD)/bin/sby:
	@mkdir -p $(BUILD)/bin
	@printf '#!/bin/sh\nexec python3 %s/sby.py "$$@"\n' $(SBY_SRC) > $@
	@chmod +x $@

# Our checks.cfg plus the list of sources, then riscv-formal's generator.
# sby 0.33 only takes `skip` (check just the last cycle) for its SMT
# engines, so it's dropped for bmc3: every check then holds at every depth
# up to its bound, not only the last. And the waveform solver goes in.
#
# (The generated .sby files depend on AIGSMT: `make clean` after changing it.)
$(CHECKS)/makefile: checks.cfg wrapper.sv $(RTL) Makefile | $(BUILD)/bin/sby
	@test -f $(RISCV_FORMAL)/checks/genchecks.py && test -f $(SBY_SRC)/sby.py || { \
	  echo "riscv-formal or sby missing: git submodule update --init vendor/riscv-formal vendor/sby"; exit 1; }
	@rm -rf $(TREE) && mkdir -p $(CORE)
	@ln -s $(RISCV_FORMAL)/checks $(TREE)/checks
	@ln -s $(RISCV_FORMAL)/insns $(TREE)/insns
	@{ cat checks.cfg; echo; echo "[verilog-files]"; \
	   echo "$(abspath wrapper.sv)"; for f in $(RTL); do echo $$f; done; } > $(CORE)/checks.cfg
	@cd $(CORE) && python3 $(RISCV_FORMAL)/checks/genchecks.py >/dev/null
	@sed -i -e '/^skip /d' -e 's/^mode bmc$$/mode bmc\naigsmt $(AIGSMT)/' $(CHECKS)/*.sby

check: $(CHECKS)/makefile
	@test -n "$(C)" || { echo "usage: make check C=<check> (see make list)"; exit 1; }
	@rm -rf $(CHECKS)/$(C)
	@$(MAKE) --no-print-directory -C $(CHECKS) $(C) >/dev/null 2>&1; \
	cat $(CHECKS)/$(C)/status

# The counterexample ABC found (engine_0/trace.aiw), replayed in Yosys's
# simulator on the same model: engine_0/trace.vcd.
trace:
	@test -n "$(C)" || { echo "usage: make trace C=<check>"; exit 1; }
	@cd $(CHECKS)/$(C) && test -f engine_0/trace.aiw || { echo "$(C) has no counterexample"; exit 1; }
	@cd $(CHECKS)/$(C) && yosys-witness aiw2yw engine_0/trace.aiw model/design_aiger.ywa engine_0/trace.yw >/dev/null && \
		yosys -q -p "read_rtlil model/design_prep.il; sim -r engine_0/trace.yw -vcd engine_0/trace.vcd -hdlname -q" 2>&1 | grep -v '^$$' || true
	@echo "$(CHECKS)/$(C)/engine_0/trace.vcd"

clean:
	rm -rf $(BUILD)
