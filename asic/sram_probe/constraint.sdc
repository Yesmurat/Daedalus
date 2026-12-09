# Relaxed on purpose: the probe checks the macro's physical integration,
# not its speed (its timing model is a placeholder).
set clk_period 20.0

create_clock -name clk -period $clk_period [get_ports clk]
set_input_delay  [expr {$clk_period * 0.2}] -clock clk [all_inputs -no_clocks]
set_output_delay [expr {$clk_period * 0.2}] -clock clk [all_outputs]
