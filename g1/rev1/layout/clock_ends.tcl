# Before the clock tree. In the RAM block the clock is also a signal: it chooses the byte at the
# data pins, and behind 12 delay cells it is the RAM's own clock. The tool counts that delayed
# clock and the pads as a branch of the chip's clock (19 ns, all others at most 6 ns) and slows
# all others to match. It also goes out through the data pads and back in through their inputs. So the pads'
# output wires are taken off while the tree is built, and put back before the cells are moved
# and the timing is repaired. layout/timing.tcl measures the RAM bus afterwards.
set ::ram_pads {}
foreach i [[ord::get_db_block] getInsts] {
    if {![regexp {^pad_MEM_(DQ|RWDS|CK)} [$i getName]]} continue
    set t [$i findITerm c2p]
    lappend ::ram_pads [list $t [$t getNet]]
    $t disconnect
}
if {[llength $::ram_pads] != 22} { error "RAM bus: [llength $::ram_pads] pads, not 22" }
rename detailed_placement_helper place_after_clock
proc detailed_placement_helper {args} {
    foreach p $::ram_pads { [lindex $p 0] connect [lindex $p 1] }
    puts "RAM bus: [llength $::ram_pads] pads connected again"
    set ::ram_pads {}
    place_after_clock {*}$args
}
# The timing analysis kept a separate path for every pair of the 2,350 clock switches, to take out
# what two clock paths have in common, and needed more than 17 GB. Without variation inside one
# chip in the libraries that correction is close to nothing, and leaving it out is the safe side.
sta::set_crpr_enabled 0
rename repair_timing_helper repair_after_clock
proc repair_timing_helper {args} {
    write_db $::env(RESULTS_DIR)/clock.odb; write_sdc -no_timestamp $::env(RESULTS_DIR)/clock.sdc
    repair_after_clock {*}$args -skip_crpr
}
