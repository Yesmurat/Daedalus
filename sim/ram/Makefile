# Each generated RAM's netlist (asic/build/ram/) against cache_ram's model
# (ramcheck_main.cpp), with functional models of its cells (cells.v).
#
#   make MACROS="ram_32x64m64 ..."    default: every netlist built
#   make MODEL=<file>                 another model, as for a planted bug

VERILATOR ?= verilator
RAM_DIR   := ../../asic/build/ram
MACROS    ?= $(basename $(notdir $(filter-out %.beh.v,$(wildcard $(RAM_DIR)/ram_*.v))))
CYCLES    ?= 200000
MODEL     ?= ../../rtl/cache/cache_ram.sv

.PHONY: all clean
all:
	@fail=0; for m in $(MACROS); do \
	  set -- $$(echo $$m | sed 's/ram_\([0-9]*\)x\([0-9]*\)m\([0-9]*\)/\1 \2 \3/'); \
	  $(VERILATOR) --cc --exe --build -O2 -Wno-fatal -Wno-lint -Wno-style -Wno-MULTIDRIVEN --top-module ramcheck_tb \
	    -GWORDS=$$1 -GBITS=$$2 -GMASK=$$3 +define+RAM_MACRO=$$m \
	    -CFLAGS "-DWORDS=$$1 -DBITS=$$2 -DMASK=$$3 -DRAM_NAME=\\\"$$m\\\"" -Mdir obj_dir_$$m \
	    ramcheck_tb.sv $(MODEL) cells.v $(RAM_DIR)/$$m.v --exe $(CURDIR)/ramcheck_main.cpp \
	    -o Vramcheck_tb > obj_dir_$$m.log 2>&1 || { tail -n 20 obj_dir_$$m.log; fail=1; continue; }; \
	  obj_dir_$$m/Vramcheck_tb +CYCLES=$(CYCLES) || fail=1; \
	done; exit $$fail

clean:
	rm -rf obj_dir_* *.log
