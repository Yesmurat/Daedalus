# Random-operand test of the M extension's multiplier and divider against a
# C++ model of the ISA (see mdu_main.cpp).
#
#   make            build and run (RANDOM=<count> operand pairs, SEED=<n>)

VERILATOR ?= verilator
RANDOM    ?= 200000
SEED      ?= 1
OBJ       := obj_dir

RTL := ../../rtl/common
SOURCES := mdu_tb.sv $(RTL)/multiplier.sv $(RTL)/divider.sv

.PHONY: all clean

all: $(OBJ)/Vmdu_tb
	@$(OBJ)/Vmdu_tb +RANDOM=$(RANDOM) +SEED=$(SEED)

$(OBJ)/Vmdu_tb: $(SOURCES) mdu_main.cpp Makefile
	@$(VERILATOR) --cc --exe --build -O3 -Wall -Wno-UNUSEDSIGNAL --top-module mdu_tb -Mdir $(OBJ) $(SOURCES) \
		--exe $(CURDIR)/mdu_main.cpp -o Vmdu_tb > build.log 2>&1 || { tail -n 20 build.log; exit 1; }

clean:
	rm -rf obj_dir build.log
