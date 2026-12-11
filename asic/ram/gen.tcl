# One cache array as a hard macro, with OpenROAD's generate_ram (asic/ram/
# Makefile): standard-cell storage, a register on the read address, a write
# port masked in groups. Writes every view the chip needs into OUT:
# <name>.v (netlist), .def, .lef (abstract), .cdl (for LVS), .spef (the
# routed block's parasitics, for timing.tcl's model). The platform's
# routing tracks, so its pins sit on the chip's tracks. The read through
# and-or gates, and stronger select buffers, inverters and clock gates:
# 32x64's read 2.7 ns, from 5.9 with the default tristate bus, whose weak
# cells drive a word's select across the row and each bit's bus.
#   env: NAME WORDS BITS MASK FOLDS OUT
set P   /OpenROAD-flow-scripts/flow/platforms/sky130hd
set n   $::env(NAME)
set out $::env(OUT)

read_lef     $P/lef/sky130_fd_sc_hd.tlef
read_lef     $P/lef/sky130_fd_sc_hd_merged.lef
read_liberty $P/lib/sky130_fd_sc_hd__tt_025C_1v80.lib

set args [list -word_size $::env(BITS) -num_words $::env(WORDS) -mask_size $::env(MASK) \
    -r_ports 1 -w_ports 1 -register_read_address 1 \
    -tapcell sky130_fd_sc_hd__tapvpwrvgnd_1 -max_tap_dist 15 \
    -routing_layer {met1 0.48} -ver_layer {met2 0.48 100} -hor_layer {met3 0.48 40} \
    -filler_cells {sky130_fd_sc_hd__fill_1 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_8} \
    -tracks $P/make_tracks.tcl \
    -read_style and_or -inv_cell sky130_fd_sc_hd__clkinv_4 \
    -cells {clock_gate sky130_fd_sc_hd__dlclkp_4 buffer sky130_fd_sc_hd__buf_8} \
    -name $n -write_behavioral_verilog $out/$n.beh.v]
if {$::env(FOLDS) > 1} { lappend args -bit_folds $::env(FOLDS) }
# EXTRA: more of generate_ram's options, from the Makefile
if {[info exists ::env(EXTRA)]} { lappend args {*}$::env(EXTRA) }
generate_ram {*}$args

check_antennas

set block [ord::get_db_block]
set dbu   [[ord::get_db_tech] getDbUnitsPerMicron]
set die   [$block getDieArea]
puts [format "MACRO %s: %.1f x %.1f um" $n [expr {double([$die dx])/$dbu}] [expr {double([$die dy])/$dbu}]]

# The cells' well pins on the supplies, as the platform has them: else
# the CDL leaves them unconnected, and LVS fails
source $P/global_connect.tcl
global_connect

# The supplies' met3 straps as their pins, where the chip's met4 stripes
# land: the generator pins them only at the block's edges
set met3 [[ord::get_db_tech] findLayer met3]
foreach s {VDD VSS} {
  set bterm [$block findBTerm $s]
  foreach swire [[$block findNet $s] getSWires] {
    foreach w [$swire getWires] {
      if {[$w isVia] || [$w getTechLayer] ne $met3} continue
      set pin [odb::dbBPin_create $bterm]
      odb::dbBox_create $pin $met3 [$w xMin] [$w yMin] [$w xMax] [$w yMax]
      $pin setPlacementStatus FIRM
    }
  }
}

write_def     $out/$n.def
write_verilog $out/$n.v
# its shapes as they are, so the pins are clear of the obstructions
write_abstract_lef $out/$n.lef
write_cdl -include_fillers -masters $P/cdl/sky130hd.cdl $out/$n.cdl

# The routed block's parasitics, for its timing model (timing.tcl)
define_process_corner -ext_model_index 0 X
extract_parasitics -ext_model_file $P/rcx_patterns.rules
write_spef $out/$n.spef
