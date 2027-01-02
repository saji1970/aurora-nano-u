# Goes on with the fine wiring of a saved round (layout/snapshots.tcl, layout/untangle.tcl). Where a wire
# may land on a pin has to be worked out without the wires, or some pins of the memories count as blocked.
if {[info commands detailed_route_all] ne ""} { return }
set wired 0; foreach net [[ord::get_db_block] getNets] { if {[$net getWire] ne "NULL"} { incr wired } }
if {!$wired} { return }
puts "go_on: $wired wires are there already"
rename detailed_route detailed_route_all
proc detailed_route {args} {
    set wires {}
    foreach net [[ord::get_db_block] getNets] {
        if {[set w [$net getWire]] ne "NULL"} { $w detach; lappend wires $w $net }
    }
    pin_access -verbose 0
    foreach {w net} $wires { $w attach $net }
    unset wires
    # From round 7 on the router's squares lie so that an edge can cut a memory's pins. If a conflict is left
    # there by then, it stops ("does not have access point", DRT-1231). So start again after round 6, up to three times.
    set report [lindex $args [expr {[lsearch $args -output_drc] + 1}]]
    for {set k 0} {$k < 3} {incr k} {
        file delete $report
        uplevel 1 [list detailed_route_all {*}$args -no_pin_access -droute_end_iter 6]
        if {[file exists $report] && [file size $report] == 0} { return }
        puts "go_on: conflicts are left after round 6, again"
    }
    uplevel 1 [list detailed_route_all {*}$args -no_pin_access]
}
