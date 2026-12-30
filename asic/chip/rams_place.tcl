# The caches' RAM macros (chip/config.mk) in one column along the die's
# left edge, the logic in one piece to its right: the macros leave little to
# route over them, so a column in the middle split the logic and congested.
# Two of an array face each other across a channel, pins in (the lower one
# R0, the upper one mirrored); pairs stand back to back. Right edges in
# line, as the side pins are there. No rows in the column, so the channels
# are for routing. Data cache at the bottom, then its tags, the instruction
# cache's data and tags. When one column is taller than the core (2 and
# 4 KB caches), the data cache's stand along the left edge and the
# instruction cache's along the right, mirrored so their pins face the logic
# between them; in two columns a side if need be. Arrays are found by their
# instances' names (dcache.sv, icache.sv), as at 2 KB both caches' tags are
# one macro.

set block   [ord::get_db_block]
set dbu     [[ord::get_db_tech] getDbUnitsPerMicron]
set site    [expr {round(0.46 * $dbu)}]
set row     [expr {round(2.72 * $dbu)}]
set channel [expr {20 * $row}]
set gap     [expr {2 * $row}]
set core    [$block getCoreArea]

set ddata *.dc.*.data_ram.*
set dtag  *.dc.*.tag_ram.*
set idata *.ic.*.data_ram.*
set itag  *.ic.*.tag_ram.*

proc up {v step} {
	expr {($v + $step - 1) / $step * $step}
}

# The instances of each array, by name, in pairs: {lo hi w h} each, and the
# column's widest macro and its height

proc pairs {arrays} {

	global block channel gap row
	set pairs  {}
	set height 0
	set width  0

	foreach a $arrays {

		set insts {}

		foreach inst [$block getInsts] {

			if {[[$inst getMaster] isBlock] && [string match $a [$inst getName]]} {
				lappend insts [list [$inst getName] $inst]
			}

		}

		if {[llength $insts] == 0 || [llength $insts] % 2} {
			error "rams_place: [llength $insts] of $a, not pairs"
		}

		set insts  [lsort -index 0 $insts]
		set master [[lindex $insts 0 1] getMaster]
		set w      [$master getWidth]
		set h      [$master getHeight]
		set width  [expr {max($width, $w)}]

		for {set i 0} {$i < [llength $insts]} {incr i 2} {
			lappend pairs [list [lindex $insts $i 1] [lindex $insts [expr {$i + 1}] 1] $w $h]
			set height [expr {$height + [up [expr {$h + $channel}] $row] + [up [expr {$h + $gap}] $row]}]
		}

	}

	return [list $pairs $width $height]

}

# A column centred in the core's height: on the left, right edges in line at
# x; on the right, mirrored, left edges in line at x

proc column {pairs width height x side} {

	global core dbu site row channel gap
	set y  [up [expr {([$core yMin] + [$core yMax] - $height) / 2}] $row]
	set y0 $y
	set lo_orient [expr {$side eq "left" ? "R0" : "MY"}]
	set hi_orient [expr {$side eq "left" ? "MX" : "R180"}]

	foreach p $pairs {

		lassign $p lo hi w h

		if {$side eq "left"} {
			set mx [expr {($x - $w) / $site * $site}]
		} else {
			set mx [up $x $site]
		}

		$lo setOrient $lo_orient
		$lo setLocation $mx $y
		$lo setPlacementStatus FIRM
		set y [up [expr {$y + $h + $channel}] $row]
		$hi setOrient $hi_orient
		$hi setLocation $mx $y
		$hi setPlacementStatus FIRM
		set y [up [expr {$y + $h + $gap}] $row]
		puts [format "rams_place: %s, %s at x %.2f" [$lo getName] [$hi getName] [expr {double($mx) / $dbu}]]

	}

	puts [format "rams_place: column %.1f x %.1f um" [expr {double($width) / $dbu}] [expr {double($y - $gap - $y0) / $dbu}]]

}

# Each side's columns, outermost first, each of arrays taken in order: one
# column if it fits the core's height; else a column a side; else two a side
# (4 KB's 48 banks), the data outside and the tags, the critical reads, next
# to the logic, a routing channel between them

proc side {columns side} {

	global core site
	set ch   [expr {round(40.0 / 0.46) * $site}]
	set edge [expr {$side eq "left" ? [$core xMin] : [$core xMax]}]

	foreach c $columns {

		lassign [pairs $c] ps width height

		if {$side eq "left"} {
			set x [expr {$edge + $width + 4 * $site}]
			column $ps $width $height $x left
			set edge [expr {$x + $ch}]
		} else {
			set x [expr {$edge - $width - 4 * $site}]
			column $ps $width $height $x right
			set edge [expr {$x - $ch}]
		}

	}

}

proc tallest {columns} {

	set h 0

	foreach c $columns {
		set h [expr {max($h, [lindex [pairs $c] 2])}]
	}

	return $h

}

set room [expr {[$core yMax] - [$core yMin]}]

if {[tallest [list [list $ddata $dtag $idata $itag]]] <= $room} {
	side [list [list $ddata $dtag $idata $itag]] left
} elseif {[tallest [list [list $ddata $dtag] [list $idata $itag]]] <= $room} {
	side [list [list $ddata $dtag]] left
	side [list [list $idata $itag]] right
} else {
	side [list [list $ddata] [list $dtag]] left
	side [list [list $idata] [list $itag]] right
}

# no rows over the macros and their channels, so no cells there: the
# channels stay for routing
set um [expr {double($dbu)}]
cut_rows -halo_width_x [expr {4 * $site / $um}] -halo_width_y [expr {($channel + $row) / $um}]
