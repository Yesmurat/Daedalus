VERILATOR ?= verilator
RTL_DIR    := ../rtl
BUILD_DIR  := obj_dir
TOP        := top

# rtl/ is organized into subfolders by role (control/, pipeline_registers/,
# memory/, common/), plus a few top-level pipeline files - one level of
# nesting, so a two-pattern wildcard is enough (no need for a recursive find).
RTL_SOURCES := $(wildcard $(RTL_DIR)/*.sv $(RTL_DIR)/*/*.sv)
RTL_INCDIRS := $(sort $(dir $(RTL_SOURCES)))

.PHONY: all clean

all: $(BUILD_DIR)/Vtop

$(BUILD_DIR)/Vtop: $(RTL_SOURCES) sim_main.cpp
	$(VERILATOR) --cc --exe --build --trace -Wall \
		-Wno-DECLFILENAME -Wno-UNUSEDSIGNAL \
		--top-module $(TOP) \
		-Mdir $(BUILD_DIR) \
		$(addprefix -I,$(RTL_INCDIRS)) $(RTL_SOURCES) \
		--exe sim_main.cpp \
		-o Vtop

clean:
	rm -rf $(BUILD_DIR)
