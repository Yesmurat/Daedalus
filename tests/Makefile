RISCV_PREFIX ?= riscv64-unknown-elf-
CC           := $(RISCV_PREFIX)gcc
ARCH         := -march=rv32i -mabi=ilp32
LDSCRIPT     := common/link.ld

BUILD_DIR := build
TESTS     := rtype itype_alu itype_load stype btype utype jtype hazards

.PHONY: all clean
.SECONDARY: # keep intermediate .elf files around for objdump inspection

all: $(foreach t,$(TESTS),$(BUILD_DIR)/$(t).imem.hex $(BUILD_DIR)/$(t).dmem.hex)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(BUILD_DIR)/%.elf: asm/%.S common/test_macros.h $(LDSCRIPT) | $(BUILD_DIR)
	$(CC) $(ARCH) -nostdlib -nostartfiles -Icommon -T$(LDSCRIPT) -o $@ $<

# elf2hex.py produces both hex files from one .elf in a single invocation;
# the dmem rule just piggybacks on the imem rule's recipe.
$(BUILD_DIR)/%.imem.hex: $(BUILD_DIR)/%.elf
	python3 ../scripts/elf2hex.py $< $(BUILD_DIR)/$*.imem.hex $(BUILD_DIR)/$*.dmem.hex

$(BUILD_DIR)/%.dmem.hex: $(BUILD_DIR)/%.imem.hex
	@:

clean:
	rm -rf $(BUILD_DIR)
