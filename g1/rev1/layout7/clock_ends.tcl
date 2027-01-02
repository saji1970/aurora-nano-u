# Before the clock tree, shorter than layout/clock_ends.tcl since there are no pads here. In the RAM block the clock
# and the RAM's strobe run through adjustable delays (62 cells that stay as they are). A clock buffer between two of
# them would change the settings, so both are taken off at their start while the tree is built, and put back before the
# cells are moved and the timing is repaired. For that time the strobe's tree starts behind its delay.
set ::ram_cut {}
foreach i [[ord::get_db_block] getInsts] {
    if {![regexp {(u_ck|u_rwds)\W+g_delay\W+0\W+u_d\W+u_d$} [$i getName]]} continue
    set t [$i findITerm A]; lappend ::ram_cut [list $t [[$t getNet] getName]]
    $i setDoNotTouch 0; $t disconnect; $i setDoNotTouch 1
}
if {[llength $::ram_cut] != 2} { error "RAM bus: [llength $::ram_cut] delays, not 2" }
set n 0
foreach i [[ord::get_db_block] getInsts] {
    if {![regexp {u_ram\W+rx_wp\W+2\W+_DFF_NN0_$} [$i getName]]} continue
    set gate [[[$i findITerm CLK] getNet] getFirstOutput]; incr n
    create_clock -name rwds_tree -period 5000 [get_pins "[[$gate getInst] getName]/[[$gate getMTerm] getName]"]
}
if {$n != 1} { error "RAM bus: $n starts of the strobe's tree, not 1" }
rename detailed_placement_helper place_after_clock
proc detailed_placement_helper {args} {
    foreach cut $::ram_cut {
        lassign $cut t net; set i [$t getInst]
        $i setDoNotTouch 0; $t connect [[ord::get_db_block] findNet $net]; $i setDoNotTouch 1
    }
    if {$::ram_cut ne ""} { delete_clock [get_clocks rwds_tree]; set_propagated_clock [all_clocks]; puts "RAM bus: [llength $::ram_cut] delays connected again"; set ::ram_cut {} }
    place_after_clock {*}$args
}
# What two clock paths have in common is not taken out of the timing: with 2,420 clock switches that needs more
# memory than we have, and leaving it out is the safe side
sta::set_crpr_enabled 0
