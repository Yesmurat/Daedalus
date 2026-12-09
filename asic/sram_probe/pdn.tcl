# The platform's standard-cell grid (sky130hd pdn.tcl), plus a grid for
# the SRAM. Its power pins are 0.49 um met3 squares in columns down the
# bit-cell array, 1.4-2 um apart; a met4 strap wide enough to take a via
# up to met5 (1.18 um or more) can't sit on each, so one vdd and one gnd
# column on each side get a 1.6 um strap - joined to the squares below
# (met3-met4) and to the core's met5 straps above (met4-met5). The macro's
# own rails tie its columns together. patch_lef.py leaves only these
# columns' squares as pins.

set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}

define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {met5}
add_pdn_stripe -grid {grid} -layer {met1} -width {0.48} -pitch {5.44} -offset {0} -followpins
add_pdn_stripe -grid {grid} -layer {met4} -width {1.600} -pitch {27.140} -offset {13.570}
add_pdn_stripe -grid {grid} -layer {met5} -width {1.600} -pitch {27.200} -offset {13.600}
add_pdn_connect -grid {grid} -layers {met1 met4}
add_pdn_connect -grid {grid} -layers {met4 met5}

define_pdn_grid -name {sram} -voltage_domains {CORE} -macro -instances {u_sram} \
  -halo {2 2 2 2}
# Offsets: each column's center, from the macro's lower-left corner
foreach {x net} {165.185 VDD 977.045 VDD 160.9 VSS 981.33 VSS} {
  add_pdn_stripe -grid {sram} -layer {met4} -width {1.6} -pitch {2000} \
    -offset $x -nets $net -number_of_straps 1
}
add_pdn_connect -grid {sram} -layers {met3 met4}
add_pdn_connect -grid {sram} -layers {met4 met5}
