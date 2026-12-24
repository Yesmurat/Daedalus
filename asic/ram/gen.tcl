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

foreach net [$block getNets] {

	if {[$net isSpecial]} {
		continue
	}

	set wire [$net getWire]

	if {$wire ne "NULL"} {
		odb::dbWire_destroy $wire
	}

}

set_routing_layers -signal met1-met3 -clock met1-met3
global_route -congestion_iterations 50
detailed_route -droute_end_iter 64 -verbose 0

for {set i 0} {$i < 5 && [repair_antennas]} {incr i} {
	detailed_route -droute_end_iter 64 -verbose 0
}

filler_placement $fills
check_antennas

set dbu [[ord::get_db_tech] getDbUnitsPerMicron]
set die [$block getDieArea]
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

			if {[$w isVia] || [$w getTechLayer] ne $met3} {
				continue
			}

			set pin [odb::dbBPin_create $bterm]
			odb::dbBox_create $pin $met3 [$w xMin] [$w yMin] [$w xMax] [$w yMax]
			$pin setPlacementStatus FIRM

		}

	}

}

# A side pin's own met3 wiring within 2 um of the edge, pin too: as an
# obstruction touching its pin it can leave the chip's router no way onto
# it. The wiring read from a DEF of it (odb's Tcl has no shape iterator).

set tech [ord::get_db_tech]
set um   [$tech getDbUnitsPerMicron]
set die  [$block getDieArea]
set side {}

foreach bterm [$block getBTerms] {

	if {[[$bterm getNet] isSpecial]} {
		continue
	}

	foreach bpin [$bterm getBPins] {

		foreach box [$bpin getBoxes] {

			if {[$box getTechLayer] eq $met3} {
				dict set side [string map {\\ {}} [[$bterm getNet] getName]] $bterm
			}

		}

	}

}

write_def $out/$n.pins.def
set f   [open $out/$n.pins.def]
set def [read $f]
close $f
file delete $out/$n.pins.def
regexp {UNITS DISTANCE MICRONS (\d+)} $def -> du
set k     [expr {$um / $du}]
set hw    [expr {[$met3 getWidth] / 2}]
set nets  [string range $def [string first "\nNETS " $def] [string first "\nEND NETS" $def]]
set bterm ""
set added 0

foreach line [split $nets \n] {

	if {[regexp {^\s*- (\S+)} $line -> name]} {
		set name  [string map {\\ {}} $name]
		set bterm [expr {[dict exists $side $name] ? [dict get $side $name] : ""}]
	}

	if {$bterm eq "" || ![regexp {(?:ROUTED|NEW) (\w+) (.*)$} $line -> layer rest]} {
		continue
	}

	# the points, * repeating the one before, and a via at the last
	set pts {}
	set x   0
	set y   0

	foreach {all px py ext} [regexp -all -inline {\( (\S+) (\S+)(?: (-?\d+))? \)} $rest] {

		if {$px ne "*"} {
			set x [expr {$px * $k}]
		}

		if {$py ne "*"} {
			set y [expr {$py * $k}]
		}

		lappend pts [list $x $y [expr {$ext eq "" ? $hw : $ext * $k}]]

	}

	set rects {}

	if {$layer eq "met3" && [llength $pts] == 2} {

		lassign [lindex $pts 0] ax ay ae
		lassign [lindex $pts 1] bx by be

		if {$ay == $by} {

			if {$ax > $bx} {
				lassign [list $bx $be $ax $ae] ax ae bx be
			}

			lappend rects [list [expr {$ax - $ae}] [expr {$ay - $hw}] [expr {$bx + $be}] [expr {$ay + $hw}]]

		} else {

			if {$ay > $by} {
				lassign [list $by $be $ay $ae] ay ae by be
			}

			lappend rects [list [expr {$ax - $hw}] [expr {$ay - $ae}] [expr {$ax + $hw}] [expr {$by + $be}]]

		}

	}

	if {[regexp {\)\s+([A-Za-z]\w*)} $rest -> via] && $via ne "RECT"} {

		set v [$tech findVia $via]

		if {$v ne "NULL"} {

			lassign [lindex $pts end] vx vy

			foreach b [$v getBoxes] {

				if {[$b getTechLayer] ne $met3} {
					continue
				}

				lappend rects [list [expr {$vx + [$b xMin]}] [expr {$vy + [$b yMin]}] [expr {$vx + [$b xMax]}] [expr {$vy + [$b yMax]}]]

			}

		}

	}

	foreach r $rects {

		lassign $r x0 y0 x1 y1

		# clipped to the 2 um strip along the side
		if {$x1 > [$die xMax] - 2 * $um} {
			set x0 [expr {max($x0, [$die xMax] - 2 * $um)}]
			set x1 [expr {min($x1, [$die xMax])}]
		} elseif {$x0 < [$die xMin] + 2 * $um} {
			set x0 [expr {max($x0, [$die xMin])}]
			set x1 [expr {min($x1, [$die xMin] + 2 * $um)}]
		} else {
			continue
		}

		set pin [odb::dbBPin_create $bterm]
		odb::dbBox_create $pin $met3 $x0 $y0 $x1 $y1
		$pin setPlacementStatus FIRM
		incr added

	}

}

puts "pins: [dict size $side] side pins, $added shapes of their wiring added"

write_def     $out/$n.def
write_verilog $out/$n.v
# its shapes as they are, so the pins are clear of the obstructions
write_abstract_lef $out/$n.lef
write_cdl -include_fillers -masters $P/cdl/sky130hd.cdl $out/$n.cdl

# The routed block's parasitics, for its timing model (timing.tcl)
define_process_corner -ext_model_index 0 X
extract_parasitics -ext_model_file $P/rcx_patterns.rules
write_spef $out/$n.spef
