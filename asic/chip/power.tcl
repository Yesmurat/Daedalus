# The routed design's power from simulated activity (make power): the
# flow's default-activity report, then again with the toggle rates and duty
# cycles of $SAIF (sim/chip_main.cpp, a window of a program's run)

source $::env(SCRIPTS_DIR)/load.tcl
load_design 6_final.odb
read_spef $::env(RESULTS_DIR)/6_final.spef

puts "== default activity"
report_power

puts "== activity from $::env(SAIF)"
read_saif -scope $::env(SAIF_SCOPE) $::env(SAIF)
report_power
