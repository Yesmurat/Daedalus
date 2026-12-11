# Randomized test of the cached memory system (cache_main.cpp): one build
# per cache configuration, each run against several memory timings. Then
# the replacement policy alone (lru_main.cpp) against a model, per
# <sets>:<ways> in LRU_CONFIGS.
#
#   make                 every configuration and timing
#   make CYCLES=<n> SEED=<n> XLEN=32|64
#   make XLEN=64 CONFIGS=1024:1024:16:4:wb:4:2 RAMS="../../asic/build/ram/ram_*.v"
#
# A configuration is <icache bytes>:<dcache bytes>:<line bytes>:<write-buffer
# entries>:<wb|wt, the data cache's write-back or write-through>:<instruction-
# cache ways>:<data-cache ways>; a timing is <latency>:<random extra latency
# per request>.

VERILATOR ?= verilator
CYCLES    ?= 1000000
SEED      ?= 1
XLEN      ?= 32
SUF       := $(filter 64,$(XLEN))

CONFIGS ?= 4096:4096:16:4:wb:4:2 4096:4096:16:4:wt:4:2 1024:1024:16:4:wb:4:2 \
           4096:4096:16:4:wb:1:1 64:64:16:1:wb:1:1 256:128:32:2:wb:1:1 32:32:8:1:wb:1:1 \
           4096:4096:16:4:wt:1:1 64:64:16:1:wt:1:1 256:128:32:2:wt:1:1 32:32:8:1:wt:1:1 1024:512:16:8:wt:1:1 \
           64:64:16:1:wb:2:2 128:128:16:1:wb:4:4 256:256:32:2:wb:4:4 \
           64:64:16:1:wt:2:2 128:128:16:2:wt:4:4
TIMINGS ?= 1:0 3:20 10:0 20:5
LRU_CONFIGS ?= 2:2 64:2 2:4 16:4

# RV64's bus words are 8 bytes, so its lines are at least 16
ifeq ($(XLEN),64)
CONFIGS := $(patsubst 32:32:8:%,32:32:16:%,$(CONFIGS))
endif

# RAMS="<netlists>": the caches on the RAM macros' netlists (asic/ram, as
# CACHE_RAM_MACROS picks them), with sim/ram's models of their cells
RAMS     ?=
RAM_SUF  := $(if $(RAMS),_rams)
RAM_ARGS := $(if $(RAMS),+define+CACHE_RAM_MACROS -Wno-fatal -Wno-MULTIDRIVEN -Wno-DECLFILENAME -Wno-UNUSEDSIGNAL ../ram/cells.v $(RAMS))

SOURCES := memsys.sv ../axi_mem.sv ../axi4_check.sv ../../rtl/bus/axi4_master.sv ../../rtl/common/store_lanes.sv $(wildcard ../../rtl/cache/*.sv)

.PHONY: all clean

all:
	@fail=0; \
	for c in $(CONFIGS); do \
	  pol=$$(echo $$c | sed 's/.*:wb:.*/write-back/; s/.*:wt:.*/write-through/'); \
	  set -- $$(echo $$c | sed 's/:wb:/:1:/; s/:wt:/:0:/' | tr : ' '); \
	  d=obj_dir_mem$(SUF)$(RAM_SUF)_$$1_$$2_$$3_$$4_$$5_$$6_$$7; \
	  $(MAKE) -s $$d/Vmemsys ICACHE=$$1 DCACHE=$$2 LINE=$$3 WB=$$4 WBACK=$$5 IWAYS=$$6 DWAYS=$$7 BUILD=$$d || exit 1; \
	  for t in $(TIMINGS); do \
	    set -- $$(echo $$c:$$t | sed 's/:wb:/:1:/; s/:wt:/:0:/' | tr : ' '); \
	    out=$$(cd $$d && ./Vmemsys +CYCLES=$(CYCLES) +SEED=$(SEED) +MEMLAT=$$8 +MEMJITTER=$$9) || fail=1; \
	    printf "I\$$ %5s B, D\$$ %5s B %-13s, %d/%d-way, %2s B lines, %d-entry buffer, latency %2s+%-2s: %s\n" \
	      $$1 $$2 "$$pol" $$6 $$7 $$3 $$4 $$8 $$9 "$$out"; \
	  done; \
	done; \
	for c in $(LRU_CONFIGS); do \
	  set -- $$(echo $$c | tr : ' '); \
	  d=obj_dir_lru_$$1_$$2; \
	  $(MAKE) -s $$d/Vcache_lru LRU_SETS=$$1 LRU_WAYS=$$2 BUILD=$$d || exit 1; \
	  out=$$($$d/Vcache_lru +CYCLES=$(CYCLES) +SEED=$(SEED)) || fail=1; \
	  printf "LRU, %3s sets of %s ways: %s\n" $$1 $$2 "$$out"; \
	done; \
	exit $$fail

obj_dir_lru_%/Vcache_lru: ../../rtl/cache/cache_lru.sv lru_main.cpp Makefile
	@$(VERILATOR) --cc --exe --build -O3 -Wall --top-module cache_lru \
		-GSETS=$(LRU_SETS) -GWAYS=$(LRU_WAYS) -CFLAGS "-DSETS=$(LRU_SETS) -DWAYS=$(LRU_WAYS)" \
		-Mdir $(BUILD) ../../rtl/cache/cache_lru.sv --exe $(CURDIR)/lru_main.cpp -o Vcache_lru \
		> $(BUILD).log 2>&1 || { tail -n 20 $(BUILD).log; exit 1; }

obj_dir_mem%/Vmemsys: $(SOURCES) $(RAMS) cache_main.cpp Makefile
	@$(VERILATOR) --cc --exe --build -O3 -Wall --assert -Wno-UNUSEDSIGNAL --top-module memsys -GXLEN=$(XLEN) -CFLAGS -DXLEN=$(XLEN) \
		-GICACHE_BYTES=$(ICACHE) -GDCACHE_BYTES=$(DCACHE) -GLINE_BYTES=$(LINE) -GWB_DEPTH=$(WB) -GWRITE_BACK="1'b$(WBACK)" \
		-GICACHE_WAYS=$(IWAYS) -GDCACHE_WAYS=$(DWAYS) -Mdir $(BUILD) $(SOURCES) $(RAM_ARGS) --exe $(CURDIR)/cache_main.cpp -o Vmemsys \
		> $(BUILD).log 2>&1 || { tail -n 20 $(BUILD).log; exit 1; }

clean:
	rm -rf obj_dir_* *.log
