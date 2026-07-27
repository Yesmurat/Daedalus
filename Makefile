# The test list is derived from whatever's vendored under
# tests/riscv-tests/isa/rv32ui/ (see tests/Makefile for the vendoring/build
# rules), so there's a single source of truth instead of a hand-maintained
# list that can drift out of sync.
TESTS := $(basename $(notdir $(wildcard tests/riscv-tests/isa/rv32ui/*.S)))

.PHONY: all sim tests clean

all: test

sim:
	$(MAKE) -C sim

tests:
	$(MAKE) -C tests

test: sim tests
	@fail=0; \
	for t in $(TESTS); do \
	  sim/obj_dir/Vtop +TESTNAME=$$t +IMEM=tests/build/$$t.imem.hex +DMEM=tests/build/$$t.dmem.hex || fail=1; \
	done; \
	exit $$fail

clean:
	$(MAKE) -C sim clean
	$(MAKE) -C tests clean
