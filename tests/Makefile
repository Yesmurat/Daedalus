RISCV_PREFIX ?= riscv64-unknown-elf-
CC           := $(RISCV_PREFIX)gcc
ARCH         := -march=rv32i -mabi=ilp32
ENV_DIR      := env
LDSCRIPT     := $(ENV_DIR)/link.ld
RVTEST_DIR   := riscv-tests/isa
MACROS_DIR   := $(RVTEST_DIR)/macros/scalar

BUILD_DIR := build

# Vendored rv32ui (official riscv-tests base integer suite) files under
# riscv-tests/isa/rv32ui/ define the test list; see that directory's
# provenance note for which upstream tests were left out and why.
TESTS := $(basename $(notdir $(wildcard $(RVTEST_DIR)/rv32ui/*.S)))

.PHONY: all clean
.SECONDARY: # keep intermediate .elf files around for objdump inspection

all: $(foreach t,$(TESTS),$(BUILD_DIR)/$(t).imem.hex $(BUILD_DIR)/$(t).dmem.hex)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(BUILD_DIR)/%.elf: $(RVTEST_DIR)/rv32ui/%.S $(ENV_DIR)/riscv_test.h $(LDSCRIPT) | $(BUILD_DIR)
	$(CC) $(ARCH) -nostdlib -nostartfiles -I$(ENV_DIR) -I$(MACROS_DIR) \
		-T$(LDSCRIPT) -o $@ $<

# elf2hex.py produces both hex files from one .elf in a single invocation;
# the dmem rule just piggybacks on the imem rule's recipe.
$(BUILD_DIR)/%.imem.hex: $(BUILD_DIR)/%.elf
	python3 ../scripts/elf2hex.py $< $(BUILD_DIR)/$*.imem.hex $(BUILD_DIR)/$*.dmem.hex

$(BUILD_DIR)/%.dmem.hex: $(BUILD_DIR)/%.imem.hex
	@:

clean:
	rm -rf $(BUILD_DIR)
