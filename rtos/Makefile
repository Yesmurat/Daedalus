# FreeRTOS on the simulated SoC: the kernel (vendor/freertos, a submodule),
# its generic RISC-V port, and the demo (main.c), run by bench/'s
# simulators.
#
#   make          build and run the demo on the SoC (single-cycle memory)
#   make cached   on the SoC with caches; bench/Makefile's ICACHE, DCACHE,
#                 MEMLAT, ... pass through
#   make test     both; fails unless both print PASS
#
# XLEN=64 builds it for RV64, in build64/.

RISCV_PREFIX ?= riscv64-unknown-elf-

ROOT   := $(abspath ..)
XLEN   ?= 32
SUF    := $(filter 64,$(XLEN))
BUILD  := $(abspath build$(SUF))
ABI    := $(if $(SUF),-mabi=lp64 -mcmodel=medany,-mabi=ilp32)
KERNEL := $(ROOT)/vendor/freertos
PORT   := $(KERNEL)/portable/GCC/RISC-V

include $(ROOT)/bench/soc.mk

SOURCES := start.S main.c console.c libc/string.c \
	$(addprefix $(KERNEL)/,tasks.c queue.c list.c timers.c portable/MemMang/heap_4.c) \
	$(PORT)/port.c $(PORT)/portASM.S

# -fno-tree-loop-distribute-patterns: else GCC turns string.c's loops into
# calls to memcpy and memset - themselves
CFLAGS := -march=rv$(XLEN)im_zicsr $(ABI) -O2 -g -Wall -Wextra \
	-ffreestanding -nostdlib -nostartfiles -fno-tree-loop-distribute-patterns \
	-DSOC_CLK_HZ=$(CLK_HZ) $(if $(TICK_HZ),-DSOC_TICK_HZ=$(TICK_HZ)) \
	-I. -Ilibc -I$(ROOT)/soc/sw -I$(KERNEL)/include -I$(PORT) \
	-I$(PORT)/chip_specific_extensions/RISCV_MTIME_CLINT_no_extensions

HEX  := $(BUILD)/rtos.hex
RUN  := MEM=$(BUILD)/rtos.hex ARGS=+MAX_SECONDS=2

.PHONY: all cached test clean

all: $(HEX)
	@$(MAKE) --no-print-directory -C $(ROOT)/bench run $(RUN)

cached: $(HEX)
	@$(MAKE) --no-print-directory -C $(ROOT)/bench run-cached $(RUN)

test: $(HEX)
	@echo "== FreeRTOS, single-cycle memory"
	@$(MAKE) --no-print-directory -C $(ROOT)/bench run $(RUN)
	@echo "== FreeRTOS, with caches"
	@$(MAKE) --no-print-directory -C $(ROOT)/bench run-cached $(RUN)

$(BUILD)/rtos.elf: $(SOURCES) $(wildcard *.h libc/*.h) link.ld Makefile $(ROOT)/bench/soc.mk
	@mkdir -p $(BUILD)
	@$(RISCV_PREFIX)gcc $(CFLAGS) -T link.ld -Wl,-Map=$(BUILD)/rtos.map -o $@ $(SOURCES) -lgcc
	@$(RISCV_PREFIX)size $@

$(HEX): $(BUILD)/rtos.elf
	@python3 $(ROOT)/scripts/elf2hex.py $< $@

clean:
	rm -rf build build64
