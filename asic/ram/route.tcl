# The second half of gen.tcl, in a fresh process (see there): the placed
# macro routed again in met1-met3, as the chip's power stripes are on met4
# over the macro, with diodes where the antenna rules want them; then its
# pins and views.
#   env: NAME OUT

set P     /OpenROAD-flow-scripts/flow/platforms/sky130hd
set n     $::env(NAME)
set out   $::env(OUT)
set fills [list sky130_fd_sc_hd__fill_1 sky130_fd_sc_hd__fill_2 sky130_fd_sc_hd__fill_4 sky130_fd_sc_hd__fill_8]

read_db $out/$n.placed.odb
set block [ord::get_db_block]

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
