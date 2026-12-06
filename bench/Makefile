# CoreMark on the SoC, in Verilator.
#
#   make          build and run it: prints CoreMark's report, then the score
#                 per MHz
#   make cached   the same on the SoC with caches (cache/cached_soc.sv):
#                 ICACHE=<bytes> DCACHE=<bytes> LINE=<bytes> MEMLAT=<cycles>
#                 (defaults 4096, 4096, 16, 10); WBACK=0 for a write-through
#                 data cache, with a WB=<entries> write buffer (default 4);
#                 IWAYS=<n> DWAYS=<n> ways (1, 2 or 4; defaults 4 and 2), or
#                 WAYS=<n> for both
#   make sweep    CoreMark against cache size and memory latency (a table)
#
# The SoC is soc/soc.sv with memories big enough for CoreMark (~12 KB of
# code). They're single-cycle synchronous RAMs, so the score per MHz is the
# core's own, with no memory system slowing it.

VERILATOR    ?= verilator
RISCV_PREFIX ?= riscv64-unknown-elf-

BUILD := build
ROOT  := ..

# The SoC's configuration. CLK_HZ is only the simulated clock: it turns the
# timer's cycles into seconds - CoreMark runs enough iterations for 10 of
# them, its minimum for a valid run - and sets the UART's bit time. The score per MHz doesn't depend on it. DMEM_ORIGIN, where data
# starts, must match link.ld.
CLK_HZ      := 16875000
BAUD        := 115200
IMEM_DEPTH  := 8192
DMEM_DEPTH  := 4096
DMEM_ORIGIN := 80010010

CORE_SOURCES := $(filter-out $(ROOT)/rtl/top.sv,$(wildcard $(ROOT)/rtl/*.sv $(ROOT)/rtl/*/*.sv))
SOURCES      := bench_top.sv $(wildcard $(ROOT)/soc/*.sv) $(wildcard $(ROOT)/cache/*.sv) $(CORE_SOURCES)

# The cached SoC's configuration; one simulator per cache configuration,
# the memory latency given at run time
ICACHE ?= 4096
DCACHE ?= 4096
LINE   ?= 16
WB     ?= 4
IWAYS  ?= $(or $(WAYS),4)
DWAYS  ?= $(or $(WAYS),2)
WBACK  ?= 1
MEMLAT ?= 10
CACHE_SIM := $(BUILD)/sim_cache_$(ICACHE)_$(DCACHE)_$(LINE)_$(WB)_$(WBACK)_$(IWAYS)_$(DWAYS)

# CoreMark: upstream's sources (coremark/, unmodified) and our port (port/).
# ITERATIONS=0 lets CoreMark pick the count itself, enough for the 10 s
# (simulated) it requires of a valid run.
CM_OPT     := -O2
CM_CFLAGS  := -march=rv32im -mabi=ilp32 $(CM_OPT) -ffreestanding -nostdlib -nostartfiles
CM_DEFINES := -DITERATIONS=0 -DFLAGS_STR='"$(CM_OPT)"'
CM_SOURCES := $(ROOT)/soc/sw/crt0.S $(wildcard coremark/*.c) $(wildcard port/*.c)
CM_DEPS    := $(CM_SOURCES) $(wildcard coremark/*.h port/*.h) $(ROOT)/soc/sw/soc.h link.ld Makefile

.PHONY: all cached sweep clean

all: $(BUILD)/sim/Vbench_top $(BUILD)/imem.hex
	@$(BUILD)/sim/Vbench_top

cached: $(CACHE_SIM)/Vbench_top $(BUILD)/imem.hex
	@$(CACHE_SIM)/Vbench_top +MEMLAT=$(MEMLAT)

sweep: $(BUILD)/imem.hex
	@python3 $(ROOT)/scripts/cache_sweep.py

$(BUILD):
	@mkdir -p $(BUILD)

$(BUILD)/coremark.elf: $(CM_DEPS) | $(BUILD)
	@$(RISCV_PREFIX)gcc $(CM_CFLAGS) $(CM_DEFINES) -Icoremark -Iport -I$(ROOT)/soc/sw \
		-T link.ld -o $@ $(CM_SOURCES) -lgcc

$(BUILD)/imem.hex: $(BUILD)/coremark.elf
	@python3 $(ROOT)/scripts/elf2hex.py $< $(BUILD)/imem.hex $(BUILD)/dmem.hex $(DMEM_ORIGIN)

$(BUILD)/sim/Vbench_top: $(SOURCES) sim_main.cpp Makefile | $(BUILD)
	@$(VERILATOR) --cc --exe --build -O3 -Wall -Wno-UNUSEDSIGNAL --top-module bench_top \
		-GCLK_HZ=$(CLK_HZ) -GBAUD=$(BAUD) -GIMEM_DEPTH=$(IMEM_DEPTH) -GDMEM_DEPTH=$(DMEM_DEPTH) \
		-GIMEM_INIT='"$(BUILD)/imem.hex"' -GDMEM_INIT='"$(BUILD)/dmem.hex"' \
		-CFLAGS "-O2 -DCLK_HZ=$(CLK_HZ) -DBAUD=$(BAUD)" -Mdir $(BUILD)/sim \
		$(SOURCES) --exe $(CURDIR)/sim_main.cpp -o Vbench_top > $(BUILD)/sim.log 2>&1 \
		|| { tail -n 20 $(BUILD)/sim.log; exit 1; }

$(CACHE_SIM)/Vbench_top: $(SOURCES) sim_main.cpp Makefile | $(BUILD)
	@$(VERILATOR) --cc --exe --build -O3 -Wall -Wno-UNUSEDSIGNAL --top-module bench_top \
		-GCLK_HZ=$(CLK_HZ) -GBAUD=$(BAUD) -GIMEM_DEPTH=$(IMEM_DEPTH) -GDMEM_DEPTH=$(DMEM_DEPTH) \
		-GIMEM_INIT='"$(BUILD)/imem.hex"' -GDMEM_INIT='"$(BUILD)/dmem.hex"' \
		-GCACHED="1'b1" -GICACHE_BYTES=$(ICACHE) -GDCACHE_BYTES=$(DCACHE) -GLINE_BYTES=$(LINE) -GWB_DEPTH=$(WB) \
		-GICACHE_WAYS=$(IWAYS) -GDCACHE_WAYS=$(DWAYS) \
		-GWRITE_BACK="1'b$(WBACK)" \
		-CFLAGS "-O2 -DCLK_HZ=$(CLK_HZ) -DBAUD=$(BAUD)" -Mdir $(CACHE_SIM) \
		$(SOURCES) --exe $(CURDIR)/sim_main.cpp -o Vbench_top > $(CACHE_SIM).log 2>&1 \
		|| { tail -n 20 $(CACHE_SIM).log; exit 1; }

clean:
	rm -rf $(BUILD)
