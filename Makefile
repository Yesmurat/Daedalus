# The test list is derived from whatever's vendored under
# tests/riscv-tests/isa/rv32ui/ (see tests/Makefile for the vendoring/build
# rules), so there's a single source of truth instead of a hand-maintained
# list that can drift out of sync.
TESTS := $(basename $(notdir $(wildcard tests/riscv-tests/isa/rv32ui/*.S)))

SPIKE_DIR   := vendor/spike
SPIKE_BUILD := $(SPIKE_DIR)/build
SPIKE_BIN   := $(SPIKE_BUILD)/spike

.PHONY: all sim tests clean spike spike-check

all: test

sim:
	$(MAKE) -C sim

tests:
	$(MAKE) -C tests

# Builds Spike straight from the vendored submodule (see README's "Checking
# against Spike" section) so spike-check works right after a clone, with no
# separate system-wide install required.
spike: $(SPIKE_BIN)

$(SPIKE_BIN):
	mkdir -p $(SPIKE_BUILD)
	cd $(SPIKE_BUILD) && ../configure && $(MAKE)

test: sim tests
	@fail=0; \
	for t in $(TESTS); do \
	  sim/obj_dir/Vtop +TESTNAME=$$t +IMEM=tests/build/$$t.imem.hex +DMEM=tests/build/$$t.dmem.hex || fail=1; \
	done; \
	exit $$fail

# Golden-model comparison against Spike (not part of `make test` since it's
# an optional extra dependency - see README's Spike section). Diffs each
# test's full retirement trace (PC + register writeback) against Spike's own
# --log-commits output for the identical binary.
spike-check: sim tests spike
	@fail=0; \
	for t in $(TESTS); do \
	  SIM_TRACE=tests/build/$$t.trace.log \
	    sim/obj_dir/Vtop +TESTNAME=$$t +IMEM=tests/build/$$t.imem.hex +DMEM=tests/build/$$t.dmem.hex >/dev/null; \
	  result=$$(SPIKE_BIN=$(abspath $(SPIKE_BIN)) python3 scripts/spike_diff.py tests/build/$$t.elf tests/build/$$t.trace.log 2>&1) || fail=1; \
	  printf "%-12s %s\n" $$t "$$result"; \
	done; \
	exit $$fail

clean:
	$(MAKE) -C sim clean
	$(MAKE) -C tests clean
