# One cache array as a hard macro, with OpenROAD's generate_ram (asic/ram/
# Makefile): standard-cell storage, a register on the read address, a write
# port masked in groups. With route.tcl after it, writes every view the
# chip needs into OUT:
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

if {$::env(FOLDS) > 1} {
	lappend args -bit_folds $::env(FOLDS)
}

# EXTRA: more of generate_ram's options, from the Makefile
if {[info exists ::env(EXTRA)]} {
	lappend args {*}$::env(EXTRA)
}

generate_ram {*}$args

set block [ord::get_db_block]

# A clock buffer for each 64 clock gates: the generator puts the clock pin
# on every one (512, 2.9 pF, in the data cache's 64x64m8), which the chip's
# clock tree can't split. The address flops stay on the pin, as the read
# starts there. Gates grouped by x, the buffer amid its group, in the
# fillers' place (the generator's cells stay put: not all are on its rows);
# then all of it routed again in met1-met3, as the chip's power stripes are
# on met4 over the macro, with diodes where the antenna rules want them.

set fills [list sky130_fd_sc_hd__fill_1 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_8]

foreach inst [$block getInsts] {

	if {[[$inst getMaster] getName] in $fills} {
		odb::dbInst_destroy $inst
	} else {
		$inst setPlacementStatus FIRM
	}

}

set clk   [$block findNet clk]
set loads {}

foreach it [$clk getITerms] {

	if {[[[$it getInst] getMaster] getName] ne "sky130_fd_sc_hd__dlclkp_4"} {
		continue
	}

	set box [[$it getInst] getBBox]
	lappend loads [list [expr {([$box xMin] + [$box xMax]) / 2}] [expr {([$box yMin] + [$box yMax]) / 2}] $it]

}

set loads [lsort -integer -index 0 $loads]
set nl    [llength $loads]
set ng    [expr {max(1, ($nl + 63) / 64)}]
set cbuf  [[ord::get_db] findMaster sky130_fd_sc_hd__clkbuf_4]

for {set g 0} {$g < $ng} {incr g} {

	set part [lrange $loads [expr {$g * $nl / $ng}] [expr {($g + 1) * $nl / $ng - 1}]]
	set net  [odb::dbNet_create $block clk_g$g]
	$net setSigType CLOCK
	set sx 0
	set sy 0

	foreach l $part {
		lassign $l x y it
		set sx [expr {$sx + $x}]
		set sy [expr {$sy + $y}]
		$it disconnect
		$it connect $net
	}

	set inst [odb::dbInst_create $block $cbuf clk_buf_$g]
	[$inst findITerm A] connect $clk
	[$inst findITerm X] connect $net
	$inst setLocation [expr {$sx / [llength $part]}] [expr {$sy / [llength $part]}]
	$inst setPlacementStatus PLACED

}

puts "clock: $nl loads on $ng buffers"

# A buffer on each read bit, in the fillers' place too: its last gate is of
# minimum size, and the chip's wire from the pin (0.23 pF) is three times
# its limit, which added 1 ns to the read there

set obuf [[ord::get_db] findMaster sky130_fd_sc_hd__buf_4]
set nq   0

foreach bterm [$block getBTerms] {

	if {![string match {Q\[*} [$bterm getName]]} {
		continue
	}

	set qnet [$bterm getNet]
	set drv  ""

	foreach it [$qnet getITerms] {

		if {[$it isOutputSignal]} {
			set drv $it
		}

	}

	if {$drv eq ""} {
		error "no driver for [$bterm getName]"
	}

	set net [odb::dbNet_create $block q_int$nq]
	$drv disconnect
	$drv connect $net
	set inst [odb::dbInst_create $block $obuf q_buf_$nq]
	[$inst findITerm A] connect $net
	[$inst findITerm X] connect $qnet
	set box [[$drv getInst] getBBox]
	$inst setLocation [$box xMin] [$box yMin]
	$inst setPlacementStatus PLACED
	incr nq

}

puts "outputs: $nq buffered"
detailed_placement

# reported, not fatal: in 16x56 the generator's own clock gates fail its
# blocked-layers check (they're DRC clean, and DRC and LVS judge the layout)

if {[catch check_placement msg]} {
	puts "check_placement: $msg"
}

# The rest in route.tcl, in a process of its own: the detailed router keeps
# what it loaded for the generator's own route (layers up to met4), so a
# second route here ignored met1-met3 and detoured a crowded net onto met4,
# under the chip's stripes (64x64m64 in the 2 KB chip)

write_db $out/$n.placed.odb
