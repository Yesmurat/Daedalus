# The chip's clock: the period the flow closes timing at, and the rate the
# UART's bit time is worked out from (asic/chip.mk, sim/Makefile)
ifeq ($(XLEN),64)
CHIP_PERIOD := 10.5
CHIP_CLK_HZ := 95238095
else
CHIP_PERIOD := 8.5
CHIP_CLK_HZ := 117647059
endif
