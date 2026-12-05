# Random-operand test of the M extension's multiplier and divider against a
# C++ model of the ISA (see mdu_main.cpp).
#
#   make            build and run (RANDOM=<count> operand pairs, SEED=<n>)

VERILATOR ?= verilator
RANDOM    ?= 200000
SEED      ?= 1

RTL := ../../rtl/common
SOURCES := mdu_tb.sv $(RTL)/multiplier.sv $(RTL)/divider.sv

.PHONY: all clean

all: obj_dir/Vmdu_tb
	@obj_dir/Vmdu_tb +RANDOM=$(RANDOM) +SEED=$(SEED)

obj_dir/Vmdu_tb: $(SOURCES) mdu_main.cpp Makefile
	@$(VERILATOR) --cc --exe --build -O3 -Wall --top-module mdu_tb $(SOURCES) \
		--exe $(CURDIR)/mdu_main.cpp -o Vmdu_tb > build.log 2>&1 || { tail -n 20 build.log; exit 1; }

clean:
	rm -rf obj_dir build.log
