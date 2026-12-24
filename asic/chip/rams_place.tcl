# The caches' RAM macros (chip/config.mk) in one column along the die's
# left edge, the logic in one piece to its right: the macros leave little to
# route over them, so a column in the middle split the logic and congested.
# Two of a shape face each other across a channel, pins in (the lower one
# R0, the upper one mirrored); pairs stand back to back. Right edges in
# line, as the side pins are there. No rows in the column, so the channels
# are for routing. Data cache at the bottom, then its tags, the instruction
# cache's data and tags.
#   env: RAM_MACRO_NAMES, instruction data and tags, data data and tags

set block   [ord::get_db_block]
set dbu     [[ord::get_db_tech] getDbUnitsPerMicron]
set site    [expr {round(0.46 * $dbu)}]
set row     [expr {round(2.72 * $dbu)}]
set channel [expr {20 * $row}]
set gap     [expr {2 * $row}]

lassign $::env(RAM_MACRO_NAMES) idata itag ddata dtag
set order [list $ddata $dtag $idata $itag]

proc up {v step} {
	expr {($v + $step - 1) / $step * $step}
}

# the instances of each macro, by name, in pairs
set pairs  {}
set height 0
set width  0

foreach m $order {

	set insts {}

	foreach inst [$block getInsts] {

		if {[[$inst getMaster] getName] eq $m} {
			lappend insts [list [$inst getName] $inst]
		}

	}

	if {[llength $insts] % 2} {
		error "rams_place: [llength $insts] of $m, not pairs"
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

# against the core's left side, centred in its height
set core [$block getCoreArea]
set xr   [expr {[$core xMin] + $width + 4 * $site}]
set y    [up [expr {([$core yMin] + [$core yMax] - $height) / 2}] $row]
set y0   $y

foreach p $pairs {
	lassign $p lo hi w h
	set x [expr {($xr - $w) / $site * $site}]
	$lo setOrient R0
	$lo setLocation $x $y
	$lo setPlacementStatus FIRM
	set y [up [expr {$y + $h + $channel}] $row]
	$hi setOrient MX
	$hi setLocation $x $y
	$hi setPlacementStatus FIRM
	set y [up [expr {$y + $h + $gap}] $row]
	puts [format "rams_place: %s, %s at x %.2f" [$lo getName] [$hi getName] [expr {double($x) / $dbu}]]
}

# no rows over the macros and their channels, so no cells there: the
# channels stay for routing

set um [expr {double($dbu)}]
cut_rows -halo_width_x [expr {4 * $site / $um}] -halo_width_y [expr {($channel + $row) / $um}]
puts [format "rams_place: column %.1f x %.1f um" [expr {double($width) / $dbu}] [expr {double($y - $gap - $y0) / $dbu}]]
