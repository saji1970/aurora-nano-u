# A chip's fine wiring takes hours, and a stopped computer loses all of it. This saves the chip after
# every round as snap/drt_iterN.odb. To go on from one, put it in place of 5_1_grt.odb (keep that one)
# and start the route step again: wires that are there stay.
file mkdir $::env(RESULTS_DIR)/snap
set_debug_level DRT snapshot 1
detailed_route_debug -snapshot_dir $::env(RESULTS_DIR)/snap
