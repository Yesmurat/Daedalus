# The core is RV64IM (RV32 is at the rv32-final tag). The test list is
# derived from whatever's vendored under tests/riscv-tests/isa/rv64ui/ (see
# tests/Makefile for the vendoring/build rules), so there's a single source
# of truth instead of a hand-maintained list that can drift out of sync.
# rv64mi's breakpoint and pmpaddr test optional extensions this core leaves
# out: debug triggers (Sdtrig) and physical memory protection.
UNSUPPORTED := breakpoint pmpaddr
TESTS := $(filter-out $(UNSUPPORTED),$(basename $(notdir $(wildcard $(foreach s,ui um mi,tests/riscv-tests/isa/rv64$(s)/*.S) tests/irq/*.S tests/fencei/*.S tests/decode/*.S tests/predict/*.S))))

# Our interrupt tests (tests/irq/) use the SoC's timer and interrupt
# registers, which Spike doesn't have: spike-check leaves them out.
IRQ_TESTS   := $(basename $(notdir $(wildcard tests/irq/*.S)))

# Ours for what the caches refuse (tests/pma/: fetches, loads and stores
# above memory), so only where there are caches: cache-test and the chip
PMA_TESTS   := $(basename $(notdir $(wildcard tests/pma/*.S)))
CACHED_TESTS := $(TESTS) $(PMA_TESTS)
SPIKE_TESTS := $(filter-out $(IRQ_TESTS),$(TESTS))

# The rv64i_m base integer and M suites vendored under
# tests/riscv-arch-test/riscv-test-suite/rv64i_m/ (see
# tests/riscv-arch-test/README.md for scope/provenance).
ARCH_TESTS := $(basename $(notdir $(wildcard tests/riscv-arch-test/riscv-test-suite/rv64i_m/I/src/*.S tests/riscv-arch-test/riscv-test-suite/rv64i_m/M/src/*.S)))

SPIKE_DIR   := vendor/spike
SPIKE_BUILD := $(SPIKE_DIR)/build
SPIKE_BIN   := $(SPIKE_BUILD)/spike

.PHONY: chip-rtl-test all print-tests sim tests test clean spike spike-check arch-tests arch-test-check synth synth-test rand-test coremark formal asic asic-test mdu-test stall-test cache-test coremark-cache cache-sweep rtos rtos-test dhrystone dhrystone-cache embench embench-cache formal-axi

all: test

# The test programs `make test` runs, for other flows (asic/Makefile)
print-tests:
	@echo $(TESTS)

sim:
	$(MAKE) -C sim

tests:
	$(MAKE) -C tests

arch-tests:
	$(MAKE) -C tests arch-tests

# Builds Spike straight from the vendored submodule (see docs/verification.md,
# "Spike") so spike-check works right after a clone, with no
# separate system-wide install required.
spike: $(SPIKE_BIN)

$(SPIKE_BIN):
	mkdir -p $(SPIKE_BUILD)
	cd $(SPIKE_BUILD) && ../configure && $(MAKE)

# Runs every riscv-tests program on the simulator binary given as $(1),
# exiting non-zero if any of them fails.
define run_riscv_tests
	@fail=0; \
	for t in $(TESTS); do \
		$(1) +TESTNAME=$$t +MEM=tests/build/$$t.hex || fail=1; \
	done; \
	exit $$fail
endef

test: sim tests
	$(call run_riscv_tests,sim/obj_dir/Vtop)

# riscv-tests again, from randomized initial state: every flip-flop and
# memory word starts random (a different pattern per seed) rather than zero,
# so a dependence on anything the reset doesn't actually set - the register
# file isn't reset at all - fails here even if `make test` passes. Prints a
# summary per seed, plus the result line of any test that fails.
RAND_SEEDS ?= 1 2 3

rand-test: tests
	$(MAKE) -C sim rand
	@fail=0;     \
	for s in $(RAND_SEEDS); do       \
		pass=0; \
		for t in $(TESTS); do \
			if out=$$(sim/obj_dir_rand/Vtop +verilator+rand+reset+2 +verilator+seed+$$s \
			          +TESTNAME=$$t +MEM=tests/build/$$t.hex 2>&1); then \
				pass=$$((pass + 1)); \
			else \
				fail=1; echo "seed $$s: $$out"; \
			fi; \
		done;   \
		echo "seed $$s: $$pass/$(words $(TESTS)) PASS"; \
	done; \
	exit $$fail

# riscv-tests again with slow memory: rtl/core/top.sv makes each memory stall at
# random (STALL_PCT percent of cycles, per seed), to test the core's
# handling of memory that can't answer in a cycle - the freeze on a data
# stall, the fetch bubbles on an instruction stall (see rtl/core/riscv.sv).
STALL_PCT ?= 30

stall-test: sim tests
	@fail=0;     \
	for s in $(RAND_SEEDS); do       \
		pass=0; \
		for t in $(TESTS); do \
			if out=$$(sim/obj_dir/Vtop +verilator+seed+$$s +ISTALL=$(STALL_PCT) +DSTALL=$(STALL_PCT) +MAX_CYCLES=5000000 \
			          +TESTNAME=$$t +MEM=tests/build/$$t.hex 2>&1); then \
				pass=$$((pass + 1)); \
			else \
				fail=1; echo "seed $$s: $$out"; \
			fi; \
		done;   \
		echo "seed $$s: $$pass/$(words $(TESTS)) PASS with $(STALL_PCT)% memory stalls"; \
	done; \
	exit $$fail

# riscv-tests on the core with its caches (rtl/core/core.sv): instruction
# and data caches, a write buffer and a latency-model main memory - then the
# memory system alone, under random traffic (sim/cache/cache_main.cpp). Each
# configuration is <icache bytes>:<dcache bytes>:<line bytes>:<write-buffer
# entries>:<memory latency>:<random extra latency per request>:<wb|wt, the
# data cache's write-back or write-through>:<instruction-cache ways>:<data-
# cache ways>. Besides the default (4 KB, 4-way and 2-way) and the chip's
# (2 KB, both 4-way), tiny caches (lines evicted all the time, a one-entry
# buffer), a jittery memory, long lines, memory as fast as a cycle,
# direct-mapped caches, and 2- and 4-way caches of two sets, where
# replacement decides almost every miss.
# Lines are at least 16 bytes: the bus words are 8.
CACHE_CONFIGS ?= 4096:4096:16:4:10:0:wb:4:2 4096:4096:16:4:10:0:wt:4:2 1024:1024:16:4:10:0:wb:4:2 \
                 4096:4096:16:4:10:0:wb:1:1 64:64:16:1:3:20:wb:1:1 128:64:32:2:1:0:wb:1:1 32:32:16:1:20:10:wb:1:1 \
                 1024:256:16:8:1:5:wb:1:1 4096:4096:16:4:10:0:wt:1:1 64:64:16:1:3:20:wt:1:1 32:32:16:1:20:10:wt:1:1 \
                 64:64:16:1:3:20:wb:2:2 128:128:16:2:1:5:wb:4:4 128:128:16:1:20:10:wb:4:4 \
                 4096:4096:16:4:10:0:wt:4:4 128:64:16:1:3:20:wt:2:2 2048:2048:16:4:10:0:wb:4:4

cache-test: tests
	@fail=0;     \
	for c in $(CACHE_CONFIGS); do \
		set -- $$(echo $$c | sed 's/:wb:/:1:/; s/:wt:/:0:/' | tr : ' '); \
		$(MAKE) -s -C sim cache ICACHE=$$1 DCACHE=$$2 LINE=$$3 WB=$$4 WBACK=$$7 IWAYS=$$8 DWAYS=$$9 >/dev/null || exit 1; \
		pass=0; \
		for t in $(CACHED_TESTS); do \
			if out=$$(sim/obj_dir_cache_$$1_$$2_$$3_$$4_$$7_$$8_$$9/Vtop +verilator+seed+1 +MEMLAT=$$5 +MEMJITTER=$$6 +MAX_CYCLES=5000000 \
			          +TESTNAME=$$t +MEM=tests/build/$$t.hex 2>&1); then \
				pass=$$((pass + 1)); \
			else \
				fail=1; echo "$$c: $$out"; \
			fi; \
		done;   \
		printf "I\$$ %5s B, D\$$ %5s B %s, %d/%d-way, %2s B lines, %d-entry buffer, latency %2s+%-2s: %d/%d PASS\n" \
			$$1 $$2 $$(echo $$c | sed 's/.*:wb:.*/write-back/; s/.*:wt:.*/write-through/') $$8 $$9 $$3 $$4 $$5 $$6 $$pass $(words $(CACHED_TESTS)); \
	done; \
	echo "Randomized memory-system test (sim/cache):"; \
	$(MAKE) -s --no-print-directory -C sim/cache || fail=1; \
	exit $$fail

# The chip (soc/chip.sv: the core, its caches as built for SKY130, the
# peripherals), main memory off it, judged from its pins: riscv-tests, then
# the FreeRTOS demo built for the chip's clock (a faster tick keeps its
# cycles per tick, and so its run, as on the SoC). CHIP_SIM picks another
# simulator of it: the routed netlist's (asic/Makefile).
include asic/chip/clock.mk
# CHIP_KB=<n>: the chip with n KB caches (sim/Makefile)
CHIP_KB       ?= 2
CHIP_RTL_SIM  := sim/obj_dir_chip$(if $(filter-out 2,$(CHIP_KB)),_$(CHIP_KB)k)/Vchip_top
CHIP_SIM      ?= $(CHIP_RTL_SIM)
# One build per clock rate: make wouldn't rebuild for a new one by itself
CHIP_RTOS_DIR := $(CURDIR)/rtos/build/chip_$(CHIP_CLK_HZ)

chip-rtl-test: tests
	@$(MAKE) -s --no-print-directory -C sim chip CHIP_KB=$(CHIP_KB) >/dev/null
	@$(MAKE) --no-print-directory chip-run

.PHONY: chip-run chip-rtos
chip-rtos:
	@$(MAKE) -s --no-print-directory -C rtos BUILD=$(CHIP_RTOS_DIR) CLK_HZ=$(CHIP_CLK_HZ) TICK_HZ=8000 \
		$(CHIP_RTOS_DIR)/rtos.hex >/dev/null

chip-run: tests chip-rtos
	@fail=0; pass=0; \
	for t in $(CACHED_TESTS); do \
		if out=$$($(CHIP_SIM) +verilator+seed+1 +verilator+rand+reset+2 +MAX_CYCLES=5000000 \
		          +TESTNAME=$$t +MEM=tests/build/$$t.hex 2>&1); then \
			pass=$$((pass + 1)); \
		else \
			fail=1; echo "$$out"; \
		fi; \
	done;   \
	echo "the chip: $$pass/$(words $(CACHED_TESTS)) PASS"; \
	$(CHIP_SIM) +UART +verilator+seed+1 +verilator+rand+reset+2 +MAX_CYCLES=40000000 +TESTNAME=freertos \
		+MEM=$(CHIP_RTOS_DIR)/rtos.hex || fail=1; \
	exit $$fail

# CHIP_SIM against the RTL: the same verdict after the same number of cycles,
# test for test and the demo. Both start zeroed: the branch predictor's table
# isn't reset, and what it holds changes cycle counts (never results).
.PHONY: chip-compare
chip-compare: tests chip-rtos
	@$(MAKE) -s --no-print-directory -C sim chip CHIP_KB=$(CHIP_KB) >/dev/null
	@fail=0; n=0; \
	for t in $(CACHED_TESTS) freertos; do \
		args="+MEM=tests/build/$$t.hex +MAX_CYCLES=5000000"; \
		if [ $$t = freertos ]; then args="+MEM=$(CHIP_RTOS_DIR)/rtos.hex +UART +MAX_CYCLES=40000000"; fi; \
		a=$$($(CHIP_SIM) +verilator+rand+reset+0 +TESTNAME=$$t $$args | tail -n 1); \
		b=$$($(CHIP_RTL_SIM) +verilator+rand+reset+0 +TESTNAME=$$t $$args | tail -n 1); \
		if [ "$$a" = "$$b" ]; then n=$$((n + 1)); else fail=1; echo "netlist: $$a  RTL: $$b"; fi; \
	done; \
	echo "cycle counts as the RTL's: $$n/$(words $(CACHED_TESTS) freertos)"; \
	exit $$fail

# Technology-independent Yosys synthesis of the core: an area report in
# synth/build/generic.stat, plus the gate-level netlist synth-test runs.
synth:
	$(MAKE) -C synth

# Same riscv-tests run as `make test`, but on the synthesized gate-level
# netlist instead of the RTL - catches anything synthesis interprets
# differently from simulation. Cycle counts should match `make test`'s
# exactly.
synth-test: synth tests
	$(MAKE) -C sim synth
	$(call run_riscv_tests,sim/obj_dir_synth/Vtop)

# Golden-model comparison against Spike (not part of `make test` since it's
# an optional extra dependency - see docs/verification.md, "Spike"). Diffs each
# test's full retirement trace (PC + register writeback) against Spike's own
# --log-commits output for the identical binary.
spike-check: sim tests spike
	@fail=0; \
	for t in $(SPIKE_TESTS); do \
		SIM_TRACE=tests/build/$$t.trace.log \
			sim/obj_dir/Vtop +TESTNAME=$$t +MEM=tests/build/$$t.hex >/dev/null; \
		result=$$(SPIKE_BIN=$(abspath $(SPIKE_BIN)) python3 scripts/spike_diff.py tests/build/$$t.elf tests/build/$$t.trace.log 2>&1) || fail=1; \
		printf "%-12s %s\n" $$t "$$result"; \
	done; \
	exit $$fail

# Golden-model comparison against Spike using riscv-arch-test's own
# signature-region convention instead of a retirement trace (not part of
# `make test`/CI for the same reason as spike-check). Each test's
# [begin_signature, end_signature) ELF symbols mark the region
# tests/env/model_test.h's RVMODEL_HALT triggers sim/sim_main.cpp to dump;
# scripts/arch_test_diff.py compares it word for word against Spike's own
# `+signature=` dump for the identical binary.
arch-test-check: sim arch-tests spike
	@fail=0; \
	for t in $(ARCH_TESTS); do \
		elf=tests/build-arch/$$t.elf; \
		sig_start=$$(riscv64-unknown-elf-nm $$elf | awk '$$3=="begin_signature"{print $$1}'); \
		sig_end=$$(riscv64-unknown-elf-nm $$elf | awk '$$3=="end_signature"{print $$1}'); \
		SIM_SIG=tests/build-arch/$$t.sig.log \
			sim/obj_dir/Vtop +TESTNAME=$$t +MEM=tests/build-arch/$$t.hex \
			+SIG_START=$$sig_start +SIG_END=$$sig_end >/dev/null; \
		result=$$(SPIKE_BIN=$(abspath $(SPIKE_BIN)) python3 scripts/arch_test_diff.py $$elf tests/build-arch/$$t.sig.log 2>&1) || fail=1; \
		printf "%-12s %s\n" $$t "$$result"; \
	done; \
	exit $$fail

# CoreMark on the SoC, simulated (see bench/Makefile): the score per MHz,
# and where the cycles go.
coremark:
	@$(MAKE) --no-print-directory -C bench

# The same on the SoC with caches (soc/cached_soc.sv): ICACHE, DCACHE,
# LINE, WB and MEMLAT pass through (see bench/Makefile).
coremark-cache:
	@$(MAKE) --no-print-directory -C bench cached

# Dhrystone 2.1 (DMIPS/MHz) and Embench-IoT 1.0 (its 19 programs and the
# score per MHz), with single-cycle memory or through the caches; built
# with picolibc (see bench/Makefile). Embench needs the vendor/embench-iot
# submodule.
dhrystone:
	@$(MAKE) --no-print-directory -C bench dhrystone

dhrystone-cache:
	@$(MAKE) --no-print-directory -C bench dhrystone-cached

embench:
	@$(MAKE) --no-print-directory -C bench embench

embench-cache:
	@$(MAKE) --no-print-directory -C bench embench-cached

# CoreMark against cache size and memory latency: a table (~4 min on 16
# cores; scripts/cache_sweep.py).
cache-sweep:
	@$(MAKE) --no-print-directory -C bench sweep

# FreeRTOS on the simulated SoC (see rtos/Makefile): the demo, which tests
# itself and prints PASS. rtos-test runs it with single-cycle memory and
# through the caches. Needs the vendor/freertos submodule.
rtos:
	@$(MAKE) --no-print-directory -C rtos

rtos-test:
	@$(MAKE) --no-print-directory -C rtos test

# Formal verification with riscv-formal (see formal/Makefile): every RV64IM
# instruction against the ISA spec, plus register, PC, ordering and
# liveness consistency, up to a bounded depth. Needs the vendor/riscv-formal
# and vendor/sby submodules.
formal:
	@$(MAKE) --no-print-directory -C formal

# The core's AXI4 and AXI4-Lite masters (rtl/bus/) proven against the
# protocol and what they were given, any depth (see formal/axi/).
formal-axi:
	@$(MAKE) --no-print-directory -C formal axi

# The M extension's multiplier and divider against a C++ model of the ISA,
# with edge-case and random operands (see sim/mdu/). riscv-formal checks the
# pipeline around them with stand-in arithmetic; this checks the arithmetic.
mdu-test:
	@$(MAKE) --no-print-directory -C sim/mdu

# RTL to GDSII in SkyWater SKY130 with OpenROAD-flow-scripts, in Docker
# (see asic/Makefile): the core as a hard macro, then riscv-tests on the
# routed netlist. `make -C asic drc lvs` for the sign-off checks.
asic:
	@$(MAKE) --no-print-directory -C asic

asic-test:
	@$(MAKE) --no-print-directory -C asic test

# The same for the chip (soc/chip.sv): its flow (hours), DRC and LVS, and
# its tests on the routed netlist
.PHONY: chip chip-signoff chip-test
chip:
	@$(MAKE) --no-print-directory -C asic DESIGN=chip
chip-signoff:
	@$(MAKE) --no-print-directory -C asic DESIGN=chip drc lvs
chip-test:
	@$(MAKE) --no-print-directory -C asic DESIGN=chip test

clean:
	$(MAKE) -C sim clean
	$(MAKE) -C sim/mdu clean
	$(MAKE) -C tests clean
	$(MAKE) -C synth clean
	$(MAKE) -C bench clean
	$(MAKE) -C rtos clean
	$(MAKE) -C formal clean
	$(MAKE) -C asic clean
