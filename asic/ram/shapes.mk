# The caches' RAM macros, for asic/ram/Makefile and asic/chip/config.mk: one
# <words>:<bits>:<mask> per array of one way - instruction data and tags,
# data data (byte writes) and tags (icache.sv, dcache.sv: 16-byte lines,
# tags of 32-bit physical addresses; 4-way and 2-way, at 2 KB both 4-way,
# so both caches' tags are one shape) - and its macro,
# ram_<words>x<bits>m<mask>, as rtl/cache/cache_ram.sv names it.

ifeq ($(KB),1)
SHAPES ?= 32:64:64 16:24:24 64:64:8 32:23:23
else ifeq ($(KB),2)
SHAPES ?= 64:64:64 32:23:23 64:64:8
else ifeq ($(KB),4)
SHAPES ?= 128:64:64 64:22:22 256:64:8 128:21:21
endif

ram_name = ram_$(word 1,$(subst :, ,$(1)))x$(word 2,$(subst :, ,$(1)))m$(word 3,$(subst :, ,$(1)))

RAM_MACROS = $(foreach s,$(SHAPES),$(call ram_name,$(s)))
