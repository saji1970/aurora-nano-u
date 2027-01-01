# openroad -exit layout/untangle.tcl: for spots where the detailed router gets stuck. The wire plan takes
# them as free, as it does not see the short wires and the many pins there. This plans the wires that
# only pass through the spots once more, with less room in them, and takes the old ones out. ODB is a
# saved round (layout/snapshots.tcl); OUT goes back into the route step, which keeps all other wires.
#   KNOTS  "x0 y0 x1 y1; x0 y0 x1 y1; ..." in um
#   LESS   part of the room in the knots that is not for planned wires (default 0.6)
read_db $::env(ODB)
set block [ord::get_db_block]; set u [$block getDbUnitsPerMicron]
set less [expr {[info exists ::env(LESS)] ? $::env(LESS) : 0.6}]
foreach l {Metal2 Metal3 Metal4 Metal5} { set_global_routing_layer_adjustment $l 0.05 }
set_routing_layers -signal Metal2-Metal5
set knots {}
foreach k [split $::env(KNOTS) ";"] {
    lassign $k x0 y0 x1 y1
    lappend knots [list [expr {int($x0 * $u)}] [expr {int($y0 * $u)}] [expr {int($x1 * $u)}] [expr {int($y1 * $u)}]]
    foreach l {Metal2 Metal3 Metal4 Metal5} {
        set_global_routing_region_adjustment "$x0 $y0 $x1 $y1" -layer $l -adjustment $less
    }
}
proc in_knot {box} {
    foreach k $::knots {
        lassign $k x0 y0 x1 y1
        if {[$box xMax] > $x0 && [$box xMin] < $x1 && [$box yMax] > $y0 && [$box yMin] < $y1} { return 1 }
    }
    return 0
}
set through {}
foreach n [$block getNets] {
    if {[$n getSigType] in {POWER GROUND CLOCK} || [$n isSpecial] || [$n isDoNotTouch]} continue
    set hit 0
    foreach g [$n getGuides] { if {[in_knot [$g getBox]]} { set hit 1; break } }
    if {!$hit || [llength [$n getITerms]] < 2} continue
    foreach t [$n getITerms] { if {[in_knot [$t getBBox]]} { set hit 0; break } }
    if {$hit} { lappend through $n }
}
proc length {n} { set s 0; foreach g [$n getGuides] { set b [$g getBox]; incr s [expr {max([$b dx], [$b dy])}] }; return $s }
set before 0; foreach n $through { incr before [length $n] }
# nets without a guide and a wire are what the planner plans, around all others
foreach n $through {
    if {[$n getWire] ne "NULL"} { odb::dbWire_destroy [$n getWire] }
    foreach g [$n getGuides] { odb::dbGuide_destroy $g }
}
grt::set_use_cugr 0      ;# only the older planner can keep the wires that are there
global_route -start_incremental -allow_congestion
global_route -end_incremental -allow_congestion -congestion_iterations 30 -verbose
set after 0; set left 0
foreach n $through {
    incr after [length $n]
    foreach g [$n getGuides] { if {[in_knot [$g getBox]]} { incr left; break } }
}
# this planner ends its ways on Metal1, which the detailed router refuses
set m1 0; set tech [[ord::get_db] getTech]; set l2 [$tech findLayer Metal2]
foreach n $through {
    foreach g [$n getGuides] {
        if {[[$g getLayer] getName] ne "Metal1"} continue
        odb::dbGuide_create $n $l2 $l2 [$g getBox] 0; odb::dbGuide_destroy $g; incr m1
    }
}
puts "untangle: $m1 guides moved from Metal1 to Metal2"
puts "untangle: [llength $through] wires planned again, $left still pass through; planned length [expr {$before / $u / 1000}] -> [expr {$after / $u / 1000}] mm"
write_db $::env(OUT)
