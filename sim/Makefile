VERILATOR ?= verilator
RTL_DIR    := ../rtl
BUILD_DIR  := obj_dir
TOP        := top

RTL_SOURCES := $(wildcard $(RTL_DIR)/*.sv)

.PHONY: all clean

all: $(BUILD_DIR)/Vtop

$(BUILD_DIR)/Vtop: $(RTL_SOURCES) sim_main.cpp
	$(VERILATOR) --cc --exe --build --trace -Wall \
		-Wno-DECLFILENAME -Wno-UNUSEDSIGNAL \
		--top-module $(TOP) \
		-Mdir $(BUILD_DIR) \
		-I$(RTL_DIR) $(RTL_SOURCES) \
		--exe sim_main.cpp \
		-o Vtop

clean:
	rm -rf $(BUILD_DIR)
