# Randomized test of the cached memory system (cache_main.cpp): one build
# per cache configuration, each run against several memory timings.
#
#   make                 every configuration and timing
#   make CYCLES=<n> SEED=<n>
#
# A configuration is <icache bytes>:<dcache bytes>:<line bytes>:<write-buffer
# entries>; a timing is <latency>:<random extra latency per request>.

VERILATOR ?= verilator
CYCLES    ?= 1000000
SEED      ?= 1

CONFIGS ?= 4096:4096:16:4 64:64:16:1 256:128:32:2 32:32:8:1 1024:512:16:8
TIMINGS ?= 1:0 3:20 10:0 20:5

SOURCES := $(wildcard ../../cache/*.sv)

.PHONY: all clean

all:
	@fail=0; \
	for c in $(CONFIGS); do \
	  set -- $$(echo $$c | tr : ' '); \
	  d=obj_dir_$$1_$$2_$$3_$$4; \
	  $(MAKE) -s $$d/Vmemsys ICACHE=$$1 DCACHE=$$2 LINE=$$3 WB=$$4 BUILD=$$d || exit 1; \
	  for t in $(TIMINGS); do \
	    set -- $$(echo $$c:$$t | tr : ' '); \
	    out=$$(cd $$d && ./Vmemsys +CYCLES=$(CYCLES) +SEED=$(SEED) +MEMLAT=$$5 +MEMJITTER=$$6) || fail=1; \
	    printf "I\$$ %5s B, D\$$ %5s B, %2s B lines, %d-entry buffer, latency %2s+%-2s: %s\n" \
	      $$1 $$2 $$3 $$4 $$5 $$6 "$$out"; \
	  done; \
	done; \
	exit $$fail

obj_dir_%/Vmemsys: $(SOURCES) cache_main.cpp Makefile
	@$(VERILATOR) --cc --exe --build -O3 -Wall -Wno-UNUSEDSIGNAL --top-module memsys \
		-GICACHE_BYTES=$(ICACHE) -GDCACHE_BYTES=$(DCACHE) -GLINE_BYTES=$(LINE) -GWB_DEPTH=$(WB) \
		-Mdir $(BUILD) $(SOURCES) --exe $(CURDIR)/cache_main.cpp -o Vmemsys \
		> $(BUILD).log 2>&1 || { tail -n 20 $(BUILD).log; exit 1; }

clean:
	rm -rf obj_dir_* *.log
