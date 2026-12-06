# Randomized test of the cached memory system (cache_main.cpp): one build
# per cache configuration, each run against several memory timings.
#
#   make                 every configuration and timing
#   make CYCLES=<n> SEED=<n>
#
# A configuration is <icache bytes>:<dcache bytes>:<line bytes>:<write-buffer
# entries>:<wb|wt, the data cache's write-back or write-through>; a timing is
# <latency>:<random extra latency per request>.

VERILATOR ?= verilator
CYCLES    ?= 1000000
SEED      ?= 1

CONFIGS ?= 4096:4096:16:4:wb 64:64:16:1:wb 256:128:32:2:wb 32:32:8:1:wb \
           4096:4096:16:4:wt 64:64:16:1:wt 256:128:32:2:wt 32:32:8:1:wt 1024:512:16:8:wt
TIMINGS ?= 1:0 3:20 10:0 20:5

SOURCES := $(wildcard ../../cache/*.sv)

.PHONY: all clean

all:
	@fail=0; \
	for c in $(CONFIGS); do \
	  pol=$$(echo $$c | sed 's/.*:wb$$/write-back/; s/.*:wt$$/write-through/'); \
	  set -- $$(echo $$c | sed 's/:wb$$/:1/; s/:wt$$/:0/' | tr : ' '); \
	  d=obj_dir_$$1_$$2_$$3_$$4_$$5; \
	  $(MAKE) -s $$d/Vmemsys ICACHE=$$1 DCACHE=$$2 LINE=$$3 WB=$$4 WBACK=$$5 BUILD=$$d || exit 1; \
	  for t in $(TIMINGS); do \
	    set -- $$(echo $$c:$$t | sed 's/:wb:/:1:/; s/:wt:/:0:/' | tr : ' '); \
	    out=$$(cd $$d && ./Vmemsys +CYCLES=$(CYCLES) +SEED=$(SEED) +MEMLAT=$$6 +MEMJITTER=$$7) || fail=1; \
	    printf "I\$$ %5s B, D\$$ %5s B %-13s, %2s B lines, %d-entry buffer, latency %2s+%-2s: %s\n" \
	      $$1 $$2 "$$pol" $$3 $$4 $$6 $$7 "$$out"; \
	  done; \
	done; \
	exit $$fail

obj_dir_%/Vmemsys: $(SOURCES) cache_main.cpp Makefile
	@$(VERILATOR) --cc --exe --build -O3 -Wall -Wno-UNUSEDSIGNAL --top-module memsys \
		-GICACHE_BYTES=$(ICACHE) -GDCACHE_BYTES=$(DCACHE) -GLINE_BYTES=$(LINE) -GWB_DEPTH=$(WB) -GWRITE_BACK="1'b$(WBACK)" \
		-Mdir $(BUILD) $(SOURCES) --exe $(CURDIR)/cache_main.cpp -o Vmemsys \
		> $(BUILD).log 2>&1 || { tail -n 20 $(BUILD).log; exit 1; }

clean:
	rm -rf obj_dir_* *.log
