# Runs before the wires are planned. As in clock_ends.tcl: without the correction for shared
# clock paths, or the timing repair needs more memory than the machine has.
sta::set_crpr_enabled 0
rename repair_timing_helper repair_with_wires
proc repair_timing_helper {args} { repair_with_wires {*}$args -skip_crpr }
# The antenna repair is the last step here and can fail for want of room: keep what came before it
source $::env(REV1)/layout/keep_routes.tcl
