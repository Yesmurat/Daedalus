# More antenna repair after detail routing (chip.mk, RAMS=1; run as
# POST_DETAIL_ROUTE_TCL): the route step's own five rounds left three
# violations in the SoC with caches built from RAM macros. Up to ten more,
# each aiming 20% under the limits and rerouting what changed; on the 9 ns
# build six rounds reached none. The step's check_antennas report follows.

set rounds 0
while { [check_antennas] && $rounds < 10 } {
  repair_antennas -ratio_margin 20
  detailed_route {*}$::all_args
  incr rounds
}
puts "antenna.tcl: $rounds more rounds"
