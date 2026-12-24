# A generated RAM's timing (asic/ram/Makefile): its netlist linked against
# the cells, the routed block's parasitics, then a report and the model the
# chip's flow reads.   env: NAME OUT

set P   /OpenROAD-flow-scripts/flow/platforms/sky130hd
set n   $::env(NAME)
set out $::env(OUT)

read_lef     $P/lef/sky130_fd_sc_hd.tlef
read_lef     $P/lef/sky130_fd_sc_hd_merged.lef
read_liberty $P/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_verilog $out/$n.v
link_design  $n
read_spef    $out/$n.spef

create_clock -name clk -period 10 [get_ports clk]
set_propagated_clock [all_clocks]
set_input_transition 0.1 [all_inputs]
set_load 0.01 [all_outputs]
set_input_delay  0 -clock clk [delete_from_list [all_inputs] [get_ports clk]]
set_output_delay 0 -clock clk [all_outputs]

puts "== clock to Q (the read)"
report_checks -from [get_clocks clk] -to [all_outputs] -path_delay max -digits 3 -fields {} -group_path_count 1
puts "== inputs to registers (setup)"
report_checks -from [all_inputs] -path_delay max -digits 3 -fields {} -group_path_count 1
puts "== worst internal"
report_checks -path_delay max -digits 3 -group_path_count 1 -format end

# the model: the boundary arcs alone, no constraints of this session's
unset_input_delay  [delete_from_list [all_inputs] [get_ports clk]]
unset_output_delay [all_outputs]
set_clock_latency -source 0 [all_clocks]
write_timing_model -library_name $n $out/$n.lib
