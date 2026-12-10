RISCV_PREFIX ?= riscv64-unknown-elf-
CC           := $(RISCV_PREFIX)gcc
# XLEN=64 builds the RV64 suites, into build64/ and build-arch64/. medany:
# at RV64, 0x8000_0000 is out of reach of an absolute address.
XLEN         ?= 32
SUF          := $(filter 64,$(XLEN))
ABI          := $(if $(SUF),-mabi=lp64 -mcmodel=medany,-mabi=ilp32)
ARCH         := -march=rv$(XLEN)im_zifencei $(ABI)
ARCH_M       := -march=rv$(XLEN)im_zicsr $(ABI)
ENV_DIR      := env
LDSCRIPT     := $(ENV_DIR)/link.ld
RVTEST_DIR   := riscv-tests/isa
MACROS_DIR   := $(RVTEST_DIR)/macros/scalar

BUILD_DIR := build$(SUF)

# Vendored rv32ui (official riscv-tests base integer suite) and rv32um (M
# extension) files under riscv-tests/isa/ define the test list; see
# riscv-tests/README.md for provenance and which upstream tests were left out
# and why.
# rv32mi's breakpoint and pmpaddr test optional extensions this core leaves
# out: debug triggers (Sdtrig) and physical memory protection.
UNSUPPORTED := breakpoint pmpaddr
UI    := $(RVTEST_DIR)/rv$(XLEN)ui
UM    := $(RVTEST_DIR)/rv$(XLEN)um
MI    := $(RVTEST_DIR)/rv$(XLEN)mi
TESTS := $(filter-out $(UNSUPPORTED),$(basename $(notdir $(wildcard $(UI)/*.S $(UM)/*.S $(MI)/*.S irq/*.S fencei/*.S decode/*.S predict/*.S))))

# riscv-arch-test (old-framework-3.x, rv32i_m/I and M - see
# tests/riscv-arch-test/README.md) builds into its own directory with its own
# env/flags, kept out of the default `all` since spike-check-style targets
# don't need it; see the arch-test-check target in the root Makefile.
ARCH_TEST_SRC_DIR := riscv-arch-test/riscv-test-suite/rv$(XLEN)i_m/I/src
ARCH_TEST_M_DIR   := riscv-arch-test/riscv-test-suite/rv$(XLEN)i_m/M/src
ARCH_TEST_ENV_DIR := riscv-arch-test/riscv-test-suite/env
ARCH_BUILD_DIR    := build-arch$(SUF)
ARCH_LDSCRIPT     := $(ENV_DIR)/arch_test_link$(SUF).ld

ARCH_TESTS := $(basename $(notdir $(wildcard $(ARCH_TEST_SRC_DIR)/*.S $(ARCH_TEST_M_DIR)/*.S)))

.PHONY: all clean arch-tests
.SECONDARY: # keep intermediate .elf files around for objdump inspection

all: $(foreach t,$(TESTS),$(BUILD_DIR)/$(t).hex)

arch-tests: $(foreach t,$(ARCH_TESTS),$(ARCH_BUILD_DIR)/$(t).hex)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(ARCH_BUILD_DIR):
	mkdir -p $(ARCH_BUILD_DIR)

# fence_i, through a copy: GNU as 2.42 (Ubuntu 24.04's) encodes the wrong
# register in a store to a numeric local label (`sh a0, 2f, t0` stores a4),
# so the two labels its stores write are renamed. Nothing else changes.
FENCE_I_GEN := $(BUILD_DIR)/fence_i

$(BUILD_DIR)/fence_i.elf: $(UI)/fence_i.S $(RVTEST_DIR)/rv64ui/fence_i.S $(ENV_DIR)/riscv_test.h $(LDSCRIPT) | $(BUILD_DIR)
	mkdir -p $(FENCE_I_GEN)/rv32ui $(FENCE_I_GEN)/rv64ui
	cp $(RVTEST_DIR)/rv32ui/fence_i.S $(FENCE_I_GEN)/rv32ui/
	sed -e 's/\b\([23]\)f\b/.Lfence_i_\1/g' -e 's/^\([23]\):/.Lfence_i_\1:/' \
		$(RVTEST_DIR)/rv64ui/fence_i.S > $(FENCE_I_GEN)/rv64ui/fence_i.S
	$(CC) $(ARCH) -nostdlib -nostartfiles -I$(ENV_DIR) -I$(MACROS_DIR) \
		-T$(LDSCRIPT) -o $@ $(FENCE_I_GEN)/rv$(XLEN)ui/fence_i.S

$(BUILD_DIR)/%.elf: $(UI)/%.S $(ENV_DIR)/riscv_test.h $(LDSCRIPT) | $(BUILD_DIR)
	$(CC) $(ARCH) -nostdlib -nostartfiles -I$(ENV_DIR) -I$(MACROS_DIR) \
		-T$(LDSCRIPT) -o $@ $<

$(BUILD_DIR)/%.elf: $(UM)/%.S $(ENV_DIR)/riscv_test.h $(LDSCRIPT) | $(BUILD_DIR)
	$(CC) $(ARCH) -nostdlib -nostartfiles -I$(ENV_DIR) -I$(MACROS_DIR) \
		-T$(LDSCRIPT) -o $@ $<

# The machine-mode tests: upstream's trap environment (env/m/), and Zicsr.
$(BUILD_DIR)/%.elf: $(MI)/%.S $(ENV_DIR)/m/riscv_test.h $(ENV_DIR)/encoding.h $(LDSCRIPT) | $(BUILD_DIR)
	$(CC) $(ARCH_M) -nostdlib -nostartfiles -I$(ENV_DIR)/m -I$(MACROS_DIR) \
		-T$(LDSCRIPT) -o $@ $<

# Our fence.i test (fencei/), in the riscv-tests' environment.
$(BUILD_DIR)/%.elf: fencei/%.S $(ENV_DIR)/riscv_test.h $(LDSCRIPT) | $(BUILD_DIR)
	$(CC) $(ARCH) -nostdlib -nostartfiles -I$(ENV_DIR) -I$(MACROS_DIR) \
		-T$(LDSCRIPT) -o $@ $<

# Our predictor test (predict/): in the riscv-tests' environment.
$(BUILD_DIR)/%.elf: predict/%.S $(ENV_DIR)/riscv_test.h $(LDSCRIPT) | $(BUILD_DIR)
	$(CC) $(ARCH) -nostdlib -nostartfiles -I$(ENV_DIR) -I$(MACROS_DIR) \
		-T$(LDSCRIPT) -o $@ $<

# Our decode test (decode/): reserved encodings, in the machine-mode
# environment.
$(BUILD_DIR)/%.elf: decode/%.S $(ENV_DIR)/m/riscv_test.h $(ENV_DIR)/encoding.h $(LDSCRIPT) | $(BUILD_DIR)
	$(CC) $(ARCH_M) -nostdlib -nostartfiles -I$(ENV_DIR)/m -I$(MACROS_DIR) \
		-T$(LDSCRIPT) -o $@ $<

# Our interrupt tests (irq/), in the same environment.
$(BUILD_DIR)/%.elf: irq/%.S irq/irq.h $(ENV_DIR)/m/riscv_test.h $(ENV_DIR)/encoding.h $(LDSCRIPT) | $(BUILD_DIR)
	$(CC) $(ARCH_M) -nostdlib -nostartfiles -I$(ENV_DIR)/m -I$(MACROS_DIR) \
		-T$(LDSCRIPT) -o $@ $<


# -DTEST_CASE_1: normally supplied per-test by RISCOF, which parses the
# check/def clauses in each test's RVTEST_CASE(...) comment string against a
# DUT capability YAML and passes back whichever TEST_CASE_N macros apply -
# RVTEST_CASE itself is a no-op assembler macro, so skipping this silently
# compiles the guarded #ifdef TEST_CASE_1 test body out entirely. All 39
# vendored rv32i_m/I and M tests use only TEST_CASE_1 (no per-test variability to
# resolve), so it's safe to just always define it here instead of pulling in
# RISCOF for what would otherwise be a single always-true condition.
$(ARCH_BUILD_DIR)/%.elf: $(ARCH_TEST_SRC_DIR)/%.S $(ENV_DIR)/model_test.h $(ARCH_LDSCRIPT) | $(ARCH_BUILD_DIR)
	$(CC) $(ARCH) -DXLEN=$(XLEN) -DTEST_CASE_1 -nostdlib -nostartfiles -I$(ENV_DIR) -I$(ARCH_TEST_ENV_DIR) \
		-T$(ARCH_LDSCRIPT) -o $@ $<

$(ARCH_BUILD_DIR)/%.elf: $(ARCH_TEST_M_DIR)/%.S $(ENV_DIR)/model_test.h $(ARCH_LDSCRIPT) | $(ARCH_BUILD_DIR)
	$(CC) $(ARCH) -DXLEN=$(XLEN) -DTEST_CASE_1 -nostdlib -nostartfiles -I$(ENV_DIR) -I$(ARCH_TEST_ENV_DIR) \
		-T$(ARCH_LDSCRIPT) -o $@ $<

# The memory image (scripts/elf2hex.py): code and data, at their addresses
# in the one RAM (rtl/memory/ram.sv).
$(BUILD_DIR)/%.hex: $(BUILD_DIR)/%.elf
	python3 ../scripts/elf2hex.py $< $@

$(ARCH_BUILD_DIR)/%.hex: $(ARCH_BUILD_DIR)/%.elf
	python3 ../scripts/elf2hex.py $< $@

clean:
	rm -rf build build64 build-arch build-arch64
