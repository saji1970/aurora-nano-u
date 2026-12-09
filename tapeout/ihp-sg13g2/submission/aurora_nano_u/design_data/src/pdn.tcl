# Aurora-Nano-U power grid, from the ihp-sg13g2/i2c-gpio-expander example (no macros).
# core voltage domain
set_voltage_domain -name {CORE} -power {VDD} -ground {VSS}

# stdcell grid
define_pdn_grid -name {grid} -voltage_domains {CORE} -pins {TopMetal1 TopMetal2}
add_pdn_stripe -grid {grid} -layer {Metal1} -width {0.44} -pitch {7.56} -offset {0} \
  -followpins -extend_to_core_ring
add_pdn_ring -grid {grid} -layers {Metal5 TopMetal1} -widths {8.0} -spacings {5.0} \
  -core_offsets {4.5} -connect_to_pads
# Metal2 and Metal3 straps: carry power and lift Metal2/Metal3 density in the
# core to IHP's 25 % window / 35 % global minimum (metal fill alone cannot,
# because the core routing leaves too few gaps for 1 um fill squares).
# The Metal2 straps sit exactly under the TopMetal1 straps, so their Via1
# connections to the cell rails are the same ones the plain grid already had.
add_pdn_stripe -grid {grid} -layer {Metal2} -width {4.0} -pitch {60.0} -offset {10.0} \
  -extend_to_core_ring
add_pdn_stripe -grid {grid} -layer {Metal3} -width {2.0} -pitch {37.8} -offset {8.0} \
  -extend_to_core_ring
add_pdn_stripe -grid {grid} -layer {TopMetal1} -width {4.0} -pitch {60.0} -offset {10.0} \
  -extend_to_core_ring
add_pdn_stripe -grid {grid} -layer {TopMetal2} -width {4.0} -pitch {60.0} -offset {10.0} \
  -extend_to_core_ring
add_pdn_connect -grid {grid} -layers {Metal1 Metal2}
add_pdn_connect -grid {grid} -layers {Metal2 Metal3}
add_pdn_connect -grid {grid} -layers {Metal2 TopMetal1}
add_pdn_connect -grid {grid} -layers {Metal3 TopMetal1}
add_pdn_connect -grid {grid} -layers {Metal5 TopMetal1}
add_pdn_connect -grid {grid} -layers {Metal5 TopMetal2}
add_pdn_connect -grid {grid} -layers {TopMetal1 TopMetal2}

