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
    uplevel 1 [list detailed_route_all {*}$args -no_pin_access]
}
