# Random-operand test of the M extension's multiplier and divider against a
# C++ model of the ISA (see mdu_main.cpp).
#
#   make            build and run (RANDOM=<count> operand pairs, SEED=<n>,
#                   XLEN=32|64)

VERILATOR ?= verilator
RANDOM    ?= 200000
SEED      ?= 1
XLEN      ?= 32
SUF       := $(filter 64,$(XLEN))
OBJ       := obj_dir$(SUF)

RTL := ../../rtl/common
SOURCES := mdu_tb.sv $(RTL)/multiplier.sv $(RTL)/divider.sv

.PHONY: all clean

all: $(OBJ)/Vmdu_tb
	@$(OBJ)/Vmdu_tb +RANDOM=$(RANDOM) +SEED=$(SEED)

$(OBJ)/Vmdu_tb: $(SOURCES) mdu_main.cpp Makefile
	@$(VERILATOR) --cc --exe --build -O3 -Wall -Wno-UNUSEDSIGNAL --top-module mdu_tb -GXLEN=$(XLEN) -CFLAGS -DXLEN=$(XLEN) -Mdir $(OBJ) $(SOURCES) \
		--exe $(CURDIR)/mdu_main.cpp -o Vmdu_tb > build$(SUF).log 2>&1 || { tail -n 20 build$(SUF).log; exit 1; }

clean:
	rm -rf obj_dir obj_dir64 build.log build64.log
