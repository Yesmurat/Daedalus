# The platform's connections, plus the SRAM's power pins (vdd, gnd), whose
# names the platform's patterns don't match

source $::env(PLATFORM_DIR)/global_connect.tcl
add_global_connection -net {VDD} -inst_pattern {u_sram} -pin_pattern {^vdd$} -power
add_global_connection -net {VSS} -inst_pattern {u_sram} -pin_pattern {^gnd$} -ground
