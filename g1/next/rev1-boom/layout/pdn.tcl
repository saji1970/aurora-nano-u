####################################
# voltage domains
####################################
set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}
#####################################
# standard cell grid
####################################
define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {TopMetal1 TopMetal2}
if { [info exists ::env(FOOTPRINT_TCL)] && $::env(FOOTPRINT_TCL) ne "" } {
  # with pads: Metal5 and TopMetal1, whose directions reach the supply pads on all four sides
  add_pdn_ring -grid {grid} -layers {Metal5 TopMetal1} -widths {12.0} -spacings {4.0} \
    -core_offsets {4.5} -connect_to_pads
  add_pdn_connect -grid {grid} -layers {Metal5 TopMetal1}
  add_pdn_connect -grid {grid} -layers {Metal5 TopMetal2}
} else {
  add_pdn_ring -grid {grid} -layers {TopMetal1 TopMetal2} -widths {5.0} -spacings {2.0} -core_offsets {4.5}
}
add_pdn_stripe -grid {grid} -layer {Metal1} -width {0.44} -pitch {7.56} -offset {0} -followpins \
  -extend_to_core_ring
add_pdn_stripe -grid {grid} -layer {TopMetal1} -width {2.200} -pitch {75.6} -offset {13.600} \
  -extend_to_core_ring
add_pdn_stripe -grid {grid} -layer {TopMetal2} -width {2.200} -pitch {75.6} -offset {13.600} \
  -extend_to_core_ring
add_pdn_connect -grid {grid} -layers {Metal1 TopMetal1}
add_pdn_connect -grid {grid} -layers {TopMetal1 TopMetal2}
####################################
# SRAM blocks: vertical Metal4 power strips inside, reached from TopMetal1 above
define_pdn_grid -name {sram} -voltage_domains {CORE} -macro -default -starts_with POWER -halo {1 1}
add_pdn_stripe -grid {sram} -layer {Metal5} -width {2.0} -pitch {30} -offset {8}
add_pdn_connect -grid {sram} -layers {Metal4 Metal5}
add_pdn_connect -grid {sram} -layers {Metal5 TopMetal1}
