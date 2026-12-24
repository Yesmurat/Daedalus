# Timing constraints for the core as a macro (see pipeline/config.mk).
#
# One clock. The memory buses are pins: inputs (instruction and load data,
# from synchronous SRAM) arrive, and outputs (addresses, store data) must
# leave, within 20% of the period - the rest of the cycle belongs to the
# memories and the wiring to them.
# The clock period in ns: CLOCK_PERIOD from the environment (asic/Makefile
# passes it), 7.4 (135 MHz) by default - about the fastest that closes timing
# after routing (see docs/asic.md).
set clk_period 7.4
if {[info exists ::env(CLOCK_PERIOD)]} { set clk_period $::env(CLOCK_PERIOD) }
set clk_io_pct 0.2

create_clock -name clk -period $clk_period [get_ports clk]

set non_clock_inputs [all_inputs -no_clocks]
set_input_delay  [expr {$clk_period * $clk_io_pct}] -clock clk $non_clock_inputs
set_output_delay [expr {$clk_period * $clk_io_pct}] -clock clk [all_outputs]

# The chip's reset pin is asynchronous (soc/chip.sv synchronizes its release)
if {[llength [get_ports -quiet rst_n]]} { set_false_path -from [get_ports rst_n] }
