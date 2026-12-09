# Programs on the simulated SoC, in Verilator; CoreMark by default.
#
#   make          build and run CoreMark: prints its report, then the score
#                 per MHz
#   make cached   the same on the SoC with caches (soc/cached_soc.sv):
#                 ICACHE=<bytes> DCACHE=<bytes> LINE=<bytes> MEMLAT=<cycles>
#                 (defaults 4096, 4096, 16, 10); WBACK=0 for a write-through
#                 data cache, with a WB=<entries> write buffer (default 4);
#                 IWAYS=<n> DWAYS=<n> ways (1, 2 or 4; defaults 4 and 2), or
#                 WAYS=<n> for both
#   make sweep    CoreMark against cache size and memory latency (a table)
#   make dhrystone / dhrystone-cached   Dhrystone 2.1: DMIPS/MHz
#   make embench / embench-cached       Embench-IoT 1.0: its 19 programs and
#                 the score per MHz (scripts/embench.py)
#   make run IMEM=<hex> DMEM=<hex>          any program (absolute paths),
#   make run-cached IMEM=<hex> DMEM=<hex>   on either SoC; ARGS=<plusargs>
#
# The simulators load programs at run time (+IMEM, +DMEM), so one per
# configuration serves them all; sim_main.cpp runs a program until it
# prints a PASS or FAIL line (CoreMark: its verdict).
#
# The SoC is soc/soc.sv with memories big enough for CoreMark (~12 KB of
# code) and FreeRTOS (soc.mk). They're single-cycle synchronous RAMs, so
# the score per MHz is the core's own, with no memory system slowing it.

VERILATOR    ?= verilator
RISCV_PREFIX ?= riscv64-unknown-elf-

BUILD := build
ROOT  := ..

# The SoC's configuration (soc.mk). CoreMark runs enough iterations for 10
# simulated seconds, its minimum for a valid run. DMEM_ORIGIN, where data
# starts, must match link.ld.
include $(dir $(lastword $(MAKEFILE_LIST)))soc.mk
DMEM_ORIGIN := 80010010

CORE_SOURCES := $(filter-out $(ROOT)/rtl/top.sv,$(wildcard $(ROOT)/rtl/*.sv $(ROOT)/rtl/*/*.sv))
SOURCES      := bench_top.sv $(wildcard $(ROOT)/soc/*.sv) $(ROOT)/sim/mainmem.sv $(CORE_SOURCES)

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
SIM       := $(BUILD)/sim/Vbench_top
CACHE_SIM := $(BUILD)/sim_cache_$(ICACHE)_$(DCACHE)_$(LINE)_$(WB)_$(WBACK)_$(IWAYS)_$(DWAYS)

# CoreMark: upstream's sources (coremark/, unmodified) and our port (port/).
# ITERATIONS=0 lets CoreMark pick the count itself, enough for the 10 s
# (simulated) it requires of a valid run.
CM_OPT     := -O2
CM_CFLAGS  := -march=rv32im -mabi=ilp32 $(CM_OPT) -ffreestanding -nostdlib -nostartfiles
CM_DEFINES := -DITERATIONS=0 -DFLAGS_STR='"$(CM_OPT)"'
CM_SOURCES := $(ROOT)/soc/sw/crt0.S $(wildcard coremark/*.c) $(wildcard port/*.c)
CM_DEPS    := $(CM_SOURCES) $(wildcard coremark/*.h port/*.h) $(ROOT)/soc/sw/soc.h link.ld Makefile soc.mk
CM_HEX     := $(BUILD)/coremark.imem.hex
CM_ARGS    := +IMEM=$(BUILD)/coremark.imem.hex +DMEM=$(BUILD)/coremark.dmem.hex

# Programs built with picolibc (Ubuntu's picolibc-riscv64-unknown-elf):
# our startup, linker script and stdio (runtime/), each program's port.
LIBC_CFLAGS := -march=rv32im_zicsr -mabi=ilp32 -O2 --specs=picolibc.specs -nostartfiles \
	-Iruntime -I$(ROOT)/soc/sw -T runtime/link.ld -Wl,--gc-sections
LIBC_SRC    := runtime/start.S runtime/runtime.c
LIBC_DEPS   := $(LIBC_SRC) runtime/runtime.h runtime/link.ld $(ROOT)/soc/sw/soc.h Makefile soc.mk

# Dhrystone 2.1 (dhrystone/, unmodified): each file compiled on its own, so
# nothing is inlined across them (the benchmark's rules). Its K&R C draws
# warnings that say nothing about the port; they're switched off.
DHRY_RUNS  := 50000
DHRY_WARN  := -Wno-implicit-int -Wno-implicit-function-declaration -Wno-return-type \
	-Wno-builtin-declaration-mismatch -Wno-int-conversion -Wno-old-style-definition
DHRY_FLAGS := $(LIBC_CFLAGS) $(DHRY_WARN) -DRUNS=$(DHRY_RUNS) -DHZ=$(CLK_HZ) -Idhrystone-port -Idhrystone
DHRY_SRC   := dhrystone/dhry_1.c dhrystone/dhry_2.c dhrystone-port/port.c
DHRY_HEX   := $(BUILD)/dhrystone.imem.hex
DHRY_ARGS  := +IMEM=$(BUILD)/dhrystone.imem.hex +DMEM=$(BUILD)/dhrystone.dmem.hex +MAX_SECONDS=5

# Embench-IoT 1.0 (vendor/embench-iot, unmodified), built as its reference
# platform's speed runs are: -O2, function sections, unused ones dropped;
# CPU_MHZ=1, so its time in ms is cycles / 1000.
EMBENCH      := $(ROOT)/vendor/embench-iot
EMBENCH_PROG := $(notdir $(wildcard $(EMBENCH)/src/*))
EMBENCH_HEX  := $(EMBENCH_PROG:%=$(BUILD)/embench/%.imem.hex)
EMBENCH_FLAGS = $(LIBC_CFLAGS) -ffunction-sections -DCPU_MHZ=1 -DWARMUP_HEAT=1 -DBENCH_NAME=$* \
	-I$(EMBENCH)/support -I$(EMBENCH)/src/$*

# the ELFs stay, for their sizes and disassembly
.SECONDARY: $(EMBENCH_PROG:%=$(BUILD)/embench/%.elf)

.PHONY: all cached sweep run run-cached sim cache-sim dhrystone dhrystone-cached embench embench-cached \
	embench-build clean

all: $(SIM) $(CM_HEX)
	@$(SIM) $(CM_ARGS)

cached: $(CACHE_SIM)/Vbench_top $(CM_HEX)
	@$(CACHE_SIM)/Vbench_top $(CM_ARGS) +MEMLAT=$(MEMLAT)

sweep: $(CM_HEX)
	@python3 $(ROOT)/scripts/cache_sweep.py

run: $(SIM)
	@$(SIM) +IMEM=$(IMEM) +DMEM=$(DMEM) $(ARGS)

run-cached: $(CACHE_SIM)/Vbench_top
	@$(CACHE_SIM)/Vbench_top +IMEM=$(IMEM) +DMEM=$(DMEM) +MEMLAT=$(MEMLAT) $(ARGS)

sim: $(SIM)
cache-sim: $(CACHE_SIM)/Vbench_top

dhrystone: $(SIM) $(DHRY_HEX)
	@$(SIM) $(DHRY_ARGS)

dhrystone-cached: $(CACHE_SIM)/Vbench_top $(DHRY_HEX)
	@$(CACHE_SIM)/Vbench_top $(DHRY_ARGS) +MEMLAT=$(MEMLAT)

embench-build: $(EMBENCH_HEX)

embench: $(SIM) $(EMBENCH_HEX)
	@python3 $(ROOT)/scripts/embench.py $(SIM)

embench-cached: $(CACHE_SIM)/Vbench_top $(EMBENCH_HEX)
	@python3 $(ROOT)/scripts/embench.py $(CACHE_SIM)/Vbench_top +MEMLAT=$(MEMLAT)

$(BUILD)/dhrystone.elf: $(DHRY_SRC) $(LIBC_DEPS) $(wildcard dhrystone/*.h dhrystone-port/sys/*.h) | $(BUILD)
	@$(RISCV_PREFIX)gcc $(DHRY_FLAGS) -o $@ $(LIBC_SRC) $(DHRY_SRC)

$(DHRY_HEX): $(BUILD)/dhrystone.elf
	@python3 $(ROOT)/scripts/elf2hex.py $< $(BUILD)/dhrystone.imem.hex $(BUILD)/dhrystone.dmem.hex $(DMEM_ORIGIN)

$(BUILD)/embench/%.elf: $(EMBENCH)/src/% embench-port/board.c $(LIBC_DEPS)
	@mkdir -p $(BUILD)/embench
	@$(RISCV_PREFIX)gcc $(EMBENCH_FLAGS) -o $@ $(LIBC_SRC) embench-port/board.c \
		$(EMBENCH)/support/main.c $(EMBENCH)/support/beebsc.c $(wildcard $(EMBENCH)/src/$*/*.c) -lm

$(BUILD)/embench/%.imem.hex: $(BUILD)/embench/%.elf
	@python3 $(ROOT)/scripts/elf2hex.py $< $(BUILD)/embench/$*.imem.hex $(BUILD)/embench/$*.dmem.hex $(DMEM_ORIGIN)

$(BUILD):
	@mkdir -p $(BUILD)

$(BUILD)/coremark.elf: $(CM_DEPS) | $(BUILD)
	@$(RISCV_PREFIX)gcc $(CM_CFLAGS) $(CM_DEFINES) -Icoremark -Iport -I$(ROOT)/soc/sw \
		-T link.ld -o $@ $(CM_SOURCES) -lgcc

$(CM_HEX): $(BUILD)/coremark.elf
	@python3 $(ROOT)/scripts/elf2hex.py $< $(BUILD)/coremark.imem.hex $(BUILD)/coremark.dmem.hex $(DMEM_ORIGIN)

$(SIM): $(SOURCES) sim_main.cpp Makefile soc.mk | $(BUILD)
	@$(VERILATOR) --cc --exe --build -O3 -Wall -Wno-UNUSEDSIGNAL --top-module bench_top \
		-GCLK_HZ=$(CLK_HZ) -GBAUD=$(BAUD) -GIMEM_DEPTH=$(IMEM_DEPTH) -GDMEM_DEPTH=$(DMEM_DEPTH) \
		-CFLAGS "-O2 -DCLK_HZ=$(CLK_HZ) -DBAUD=$(BAUD)" -Mdir $(BUILD)/sim \
		$(SOURCES) --exe $(CURDIR)/sim_main.cpp -o Vbench_top > $(BUILD)/sim.log 2>&1 \
		|| { tail -n 20 $(BUILD)/sim.log; exit 1; }

$(CACHE_SIM)/Vbench_top: $(SOURCES) sim_main.cpp Makefile soc.mk | $(BUILD)
	@$(VERILATOR) --cc --exe --build -O3 -Wall -Wno-UNUSEDSIGNAL --top-module bench_top \
		-GCLK_HZ=$(CLK_HZ) -GBAUD=$(BAUD) -GIMEM_DEPTH=$(IMEM_DEPTH) -GDMEM_DEPTH=$(DMEM_DEPTH) \
		-GCACHED="1'b1" -GICACHE_BYTES=$(ICACHE) -GDCACHE_BYTES=$(DCACHE) -GLINE_BYTES=$(LINE) -GWB_DEPTH=$(WB) \
		-GICACHE_WAYS=$(IWAYS) -GDCACHE_WAYS=$(DWAYS) \
		-GWRITE_BACK="1'b$(WBACK)" \
		-CFLAGS "-O2 -DCLK_HZ=$(CLK_HZ) -DBAUD=$(BAUD)" -Mdir $(CACHE_SIM) \
		$(SOURCES) --exe $(CURDIR)/sim_main.cpp -o Vbench_top > $(CACHE_SIM).log 2>&1 \
		|| { tail -n 20 $(CACHE_SIM).log; exit 1; }

clean:
	rm -rf $(BUILD)
