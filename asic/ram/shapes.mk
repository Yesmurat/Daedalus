# The caches' RAM macros, for asic/ram/Makefile and asic/chip.mk: one
# <words>:<bits>:<mask> per array of one way - instruction data and tags,
# data data (byte writes) and tags (icache.sv, dcache.sv: 16-byte lines,
# 4 and 2 ways) - and its macro, ram_<words>x<bits>m<mask>, as
# rtl/cache/cache_ram.sv names it.

ifeq ($(XLEN)$(KB),641)
SHAPES ?= 32:64:64 16:56:56 64:64:8 32:55:55
else ifeq ($(XLEN)$(KB),644)
SHAPES ?= 128:64:64 64:54:54 256:64:8 128:53:53
endif

ram_name = ram_$(word 1,$(subst :, ,$(1)))x$(word 2,$(subst :, ,$(1)))m$(word 3,$(subst :, ,$(1)))
RAM_MACROS = $(foreach s,$(SHAPES),$(call ram_name,$(s)))
