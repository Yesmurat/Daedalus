# The platform's power grid (sky130hd pdn.tcl) and one for the caches' RAM
# macros (chip/config.mk): their supplies are met3 straps (asic/ram), so
# met4 stripes over each, onto the straps and up to the met5 stripes; in
# every orientation rams_place.tcl uses (the right column's are mirrored).

set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}

define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {met5}
add_pdn_stripe -grid {grid} -layer {met1} -width {0.48} -pitch {5.44} -offset {0} -followpins
add_pdn_stripe -grid {grid} -layer {met4} -width {1.600} -pitch {27.140} -offset {13.570}
add_pdn_stripe -grid {grid} -layer {met5} -width {1.600} -pitch {27.200} -offset {13.600}
add_pdn_connect -grid {grid} -layers {met1 met4}
add_pdn_connect -grid {grid} -layers {met4 met5}

define_pdn_grid -name {rams} -voltage_domains {CORE} -macro -cells $::env(RAM_MACRO_NAMES) \
	-orient {R0 MX MY R180} -halo {2.0 2.0 2.0 2.0} -grid_over_boundary
add_pdn_stripe -grid {rams} -layer {met4} -width {1.600} -pitch {27.140} -offset {13.570}
add_pdn_connect -grid {rams} -layers {met3 met4}
add_pdn_connect -grid {rams} -layers {met4 met5}
