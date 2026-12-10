# Formal verification of the core with riscv-formal (vendor/riscv-formal),
# driven by SymbiYosys (vendor/sby) and ABC's bmc3 engine, which ships with
# Yosys. Two runs of the same checks:
#
#   checks   single-cycle memories, depth 25 (checks.cfg)
#   stalls   both memories free to stall, depth 12 (stalls.cfg)
#
#   make                     generate and run every check, then a summary
#   make list                list the checks
#   make check C=<run>/<check>   run one, e.g. make check C=stalls/reg_ch0
#   make trace C=<run>/<check>   after it fails: its counterexample as a waveform
#   make axi                 the core's AXI4 and AXI4-Lite masters against the
#                            protocol (axi/*.sby): proofs, any depth (ABC pdr)
#
# Each check runs in build/rf/cores/daedalus/<run>/<check>/, with its log
# there.
#
# XLEN=64 checks the RV64 core, in build/64/, with the configurations derived
# from the same files (cfg64.sed).

ROOT  := ..
XLEN  ?= 32
BUILD := build$(if $(filter 64,$(XLEN)),/64)

RISCV_FORMAL := $(abspath $(ROOT)/vendor/riscv-formal)
SBY_SRC      := $(abspath $(ROOT)/vendor/sby/sbysrc)

# riscv-formal's check generator expects to run in <its tree>/cores/<core>/
# - so a tree of our own, linking to its checks and instruction specs.
TREE := $(BUILD)/rf
CORE := $(TREE)/cores/daedalus
RUNS := checks stalls
STAMP := $(CORE)/.generated

# The pipeline's sources (riscv.sv), minus the simulation top and memories,
# and the caches and the core around them (rtl/core.sv).
RTL := $(filter-out %/rtl/top.sv %/memory/ram.sv %/rtl/core.sv \
         $(abspath $(wildcard $(ROOT)/rtl/cache/*.sv $(ROOT)/rtl/bus/*.sv)),\
       $(abspath $(wildcard $(ROOT)/rtl/*.sv $(ROOT)/rtl/*/*.sv)))

JOBS ?= $(shell nproc)

# When a check fails, sby can replay the counterexample through an SMT
# solver to write a waveform. The usual one, Yices, isn't packaged for
# Ubuntu, and Z3 takes far too long at it, so by default it doesn't: `make
# trace` gets the waveform from Yosys's simulator instead.
AIGSMT ?= none

# The generated makefiles call `sby`: the vendored one, pinned to match
# Yosys 0.33, runs straight from its source tree.
export PATH := $(abspath $(BUILD)/bin):$(PATH)

.PHONY: all list check trace axi clean

all: $(STAMP)
	@for r in $(RUNS); do \
	  $(MAKE) --no-print-directory -k -j$(JOBS) -C $(CORE)/$$r all >/dev/null 2>&1; \
	done; \
	pass=0; fail=0; \
	for r in $(RUNS); do \
	  for d in $$(cd $(CORE)/$$r && ls -d */ | tr -d /); do \
	    st=$$(cut -d' ' -f1 $(CORE)/$$r/$$d/status 2>/dev/null || echo ERROR); \
	    secs=$$(cut -d' ' -f3 $(CORE)/$$r/$$d/status 2>/dev/null); \
	    printf "%-30s %-6s %5ss\n" $$r/$$d $$st "$$secs"; \
	    if [ "$$st" = PASS ]; then pass=$$((pass+1)); else fail=$$((fail+1)); fi; \
	  done; \
	done; \
	echo "$$pass passed, $$fail failed"; \
	[ $$fail -eq 0 ]

list: $(STAMP)
	@for r in $(RUNS); do sed -n 's/^all: //p' $(CORE)/$$r/makefile | tr ' ' '\n' | sed "s|^|$$r/|"; done

$(BUILD)/bin/sby:
	@mkdir -p $(BUILD)/bin
	@printf '#!/bin/sh\nexec python3 %s/sby.py "$$@"\n' $(SBY_SRC) > $@
	@chmod +x $@

# riscv-formal's checks, linked; for RV64 a copy, as its csrc_any check holds
# the value written in 32 bits (rvfi_csrc_any_check.sv, csr_rsval), and so
# fails on any CSR holding more
ifeq ($(XLEN),64)
CHECKS_DIR = cp -r $(RISCV_FORMAL)/checks $(TREE)/checks && \
	sed -i 's/wire \[31:0\] csr_rsval/wire [`RISCV_FORMAL_XLEN-1:0] csr_rsval/' $(TREE)/checks/rvfi_csrc_any_check.sv && \
	grep -q 'XLEN-1:0\] csr_rsval' $(TREE)/checks/rvfi_csrc_any_check.sv
else
CHECKS_DIR = ln -s $(RISCV_FORMAL)/checks $(TREE)/checks
endif

# Each run's .cfg plus the list of sources, then riscv-formal's generator.
# sby 0.33 only takes `skip` (check just the last cycle) for its SMT
# engines, so it's dropped for bmc3: every check then holds at every depth
# up to its bound, not only the last. And the waveform solver goes in.
#
# (The generated .sby files depend on AIGSMT: `make clean` after changing it.)
$(STAMP): $(addsuffix .cfg,$(RUNS)) wrapper.sv $(RTL) Makefile $(if $(filter 64,$(XLEN)),cfg64.sed) | $(BUILD)/bin/sby
	@test -f $(RISCV_FORMAL)/checks/genchecks.py && test -f $(SBY_SRC)/sby.py || { \
	  echo "riscv-formal or sby missing: git submodule update --init vendor/riscv-formal vendor/sby"; exit 1; }
	@rm -rf $(TREE) && mkdir -p $(CORE)
	@$(CHECKS_DIR)
	@ln -s $(RISCV_FORMAL)/insns $(TREE)/insns
	@for r in $(RUNS); do \
	  { $(if $(filter 64,$(XLEN)),sed -f cfg64.sed,cat) $$r.cfg; echo; echo "[verilog-files]"; \
	    echo "$(abspath wrapper.sv)"; for f in $(RTL); do echo $$f; done; } > $(CORE)/$$r.cfg; \
	  (cd $(CORE) && python3 $(RISCV_FORMAL)/checks/genchecks.py $$r >/dev/null) || exit 1; \
	  sed -i -e '/^skip /d' -e 's/^mode bmc$$/mode bmc\naigsmt $(AIGSMT)/' $(CORE)/$$r/*.sby; \
	done
	@touch $@

check: $(STAMP)
	@test -n "$(C)" || { echo "usage: make check C=<run>/<check> (see make list)"; exit 1; }
	@rm -rf $(CORE)/$(C)
	@$(MAKE) --no-print-directory -C $(CORE)/$(dir $(C)) $(notdir $(C)) >/dev/null 2>&1; \
	cat $(CORE)/$(C)/status

# The counterexample ABC found (engine_0/trace.aiw), replayed in Yosys's
# simulator on the same model: engine_0/trace.vcd.
trace:
	@test -n "$(C)" || { echo "usage: make trace C=<run>/<check>"; exit 1; }
	@cd $(CORE)/$(C) && test -f engine_0/trace.aiw || { echo "$(C) has no counterexample"; exit 1; }
	@cd $(CORE)/$(C) && yosys-witness aiw2yw engine_0/trace.aiw model/design_aiger.ywa engine_0/trace.yw >/dev/null && \
		yosys -q -p "read_rtlil model/design_prep.il; sim -r engine_0/trace.yw -vcd engine_0/trace.vcd -hdlname -q" 2>&1 | grep -v '^$$' || true
	@echo "$(CORE)/$(C)/engine_0/trace.vcd"

# The AXI masters (rtl/bus/), each proven against its properties
# (axi/*_props.sv) in every configuration its .sby lists
AXI_SBY := $(wildcard axi/*.sby)

axi: | $(BUILD)/bin/sby
	@mkdir -p $(BUILD)/axi; fail=0; \
	for f in $(AXI_SBY); do \
	  n=$$(basename $$f .sby); \
	  for t in $$(sed -n '/^\[tasks\]/,/^\[options\]/p' $$f | grep -v '^\[' | grep -v '^$$'); do \
	    (cd axi && sby -f -d ../$(BUILD)/axi/$${n}_$$t $$n.sby $$t >/dev/null 2>&1); \
	    st=$$(cut -d' ' -f1 $(BUILD)/axi/$${n}_$$t/status 2>/dev/null); \
	    printf "%-30s %s\n" $$n/$$t "$${st:-ERROR}"; \
	    [ "$$st" = PASS ] || fail=1; \
	  done; \
	done; \
	exit $$fail

clean:
	rm -rf $(BUILD)
