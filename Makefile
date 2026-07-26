TESTS := rtype itype_alu itype_load stype btype utype jtype hazards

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
