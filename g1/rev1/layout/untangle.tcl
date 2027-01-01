# openroad -exit layout/untangle.tcl: for spots where the detailed router gets stuck. The wire plan takes
# them as free, as it does not see the short wires and the many pins there. This pushes the cells around
# each spot a little apart, so that its middle is free of cells, and takes out the wires of the moved
# cells (KNOTS: and of nets that only pass through). All other wires stay. ODB is a saved round
# (layout/snapshots.tcl); OUT goes back into the route step, which goes on from there (layout/go_on.tcl).
#   HOLES  "x y hole reach; ..." in um: cells up to `reach` away move so that `hole` around x y gets free;
#          "x y hole reach h" moves them only to the left and right, for a channel between memories
#   KNOTS  "x0 y0 x1 y1; ..." in um: wires that only pass through are planned again, with less room here
#   LESS   part of the room in the knots that is not for planned wires (default 0.5)
#   CLOSED "x0 y0 x1 y1; ..." in um: no newly planned wires here
#   ROUNDS of the planner (default 6; with thousands of wires 30 take more than a quarter of an hour)
read_db $::env(ODB)
set block [ord::get_db_block]; set u [$block getDbUnitsPerMicron]
set less [expr {[info exists ::env(LESS)] ? $::env(LESS) : 0.5}]
proc list_of {name} {
    if {![info exists ::env($name)]} { return {} }
    return [lmap k [split $::env($name) ";"] { string trim $k }]
}
foreach l {Metal2 Metal3 Metal4 Metal5} { set_global_routing_layer_adjustment $l 0.05 }
set_routing_layers -signal Metal2-Metal5
set knots {}
foreach k [list_of KNOTS] {
    lappend knots [lmap c $k { expr {int($c * $u)} }]
    foreach l {Metal2 Metal3 Metal4 Metal5} { set_global_routing_region_adjustment $k -layer $l -adjustment $less }
}
foreach k [list_of CLOSED] {
    foreach l {Metal2 Metal3 Metal4 Metal5} { set_global_routing_region_adjustment $k -layer $l -adjustment 1.0 }
}
proc in_knot {box} {
    foreach k $::knots {
        lassign $k x0 y0 x1 y1
        if {[$box xMax] > $x0 && [$box xMin] < $x1 && [$box yMax] > $y0 && [$box yMin] < $y1} { return 1 }
    }
    return 0
}
array set again {}      ;# the nets to plan again
# the cells: a cell at distance r goes to sqrt(hole^2 + r^2 (1 - hole^2 / reach^2)), which keeps the
# density of all around the hole the same and leaves what is at the edge in its place
set moved {}; set far 0
foreach c [$block getInsts] {
    if {[[$c getMaster] isBlock] || [$c getPlacementStatus] ne "PLACED" || [regexp {clkbuf|delaybuf|clkload} [$c getName]]} continue
    lassign [$c getLocation] x0 y0; set x [expr {$x0 / double($u)}]; set y [expr {$y0 / double($u)}]
    set dx 0; set dy 0
    foreach h [list_of HOLES] {
        lassign $h hx hy hole reach how
        set ex [expr {$x - $hx}]; set ey [expr {$y - $hy}]
        if {$how eq "h"} {
            if {abs($ex) >= $reach || abs($ey) > 170} continue
            set new [expr {$hole + abs($ex) * (1 - double($hole) / $reach)}]
            set dx [expr {$dx + ($ex < 0 ? -1 : 1) * ($new - abs($ex))}]
        } else {
            set r [expr {max(0.5, hypot($ex, $ey))}]
            if {$r >= $reach} continue
            set new [expr {sqrt($hole * $hole + $r * $r * (1 - double($hole) * $hole / $reach / $reach))}]
            set dx [expr {$dx + $ex / $r * ($new - $r)}]; set dy [expr {$dy + $ey / $r * ($new - $r)}]
        }
    }
    if {hypot($dx, $dy) < 2} continue
    $c setLocation [expr {int(($x + $dx) * $u)}] [expr {int(($y + $dy) * $u)}]
    lappend moved $c $x0 $y0
}
if {[llength $moved]} {
    array set mine {}; foreach {c x y} $moved { set mine([$c getName]) 1 }
    set held {}
    foreach c [$block getInsts] {
        if {[$c getPlacementStatus] eq "PLACED" && ![info exists mine([$c getName])]} { $c setPlacementStatus FIRM; lappend held $c }
    }
    detailed_placement -max_displacement {600 60}
    check_placement -verbose
    foreach c $held { $c setPlacementStatus PLACED }
    set n 0
    foreach {c x0 y0} $moved {
        lassign [$c getLocation] x y
        if {$x == $x0 && $y == $y0} continue
        incr n; set far [expr {max($far, hypot($x - $x0, $y - $y0) / $u)}]
        foreach t [$c getITerms] {
            set net [$t getNet]
            if {$net eq "NULL" || [$net getSigType] in {POWER GROUND}} continue
            if {[$net getWire] ne "NULL"} { odb::dbWire_destroy [$net getWire] }
            set rewired([$net getName]) 1
        }
    }
    puts "untangle: $n cells moved, by up to [format %.0f $far] um, [array size rewired] nets need new wires"
    source [file dirname [info script]]/lead_guides.tcl; lead_guides      ;# to the new places; the rest of their plan stays
}
set through 0
foreach n [$block getNets] {
    if {[$n getSigType] in {POWER GROUND CLOCK} || [$n isSpecial] || [$n isDoNotTouch] || [info exists rewired([$n getName])]} continue
    set hit 0
    foreach g [$n getGuides] { if {[in_knot [$g getBox]]} { set hit 1; break } }
    if {!$hit || [llength [$n getITerms]] < 2} continue
    foreach t [$n getITerms] { if {[in_knot [$t getBBox]]} { set hit 0; break } }
    if {$hit} { set again([$n getName]) $n; incr through }
}
proc length {} {
    set s 0
    foreach {name n} [array get ::again] { foreach g [$n getGuides] { set b [$g getBox]; incr s [expr {max([$b dx], [$b dy])}] } }
    return [format %.0f [expr {$s / $::u / 1000.0}]]
}
if {![array size again]} { write_db $::env(OUT); exit }
set before [length]
# nets without a guide and a wire are what the planner plans, around all others
foreach {name n} [array get again] {
    if {[$n getWire] ne "NULL"} { odb::dbWire_destroy [$n getWire] }
    foreach g [$n getGuides] { odb::dbGuide_destroy $g }
}
grt::set_use_cugr 0      ;# only the older planner can keep the wires that are there
global_route -start_incremental -allow_congestion
global_route -end_incremental -allow_congestion -congestion_iterations [expr {[info exists ::env(ROUNDS)] ? $::env(ROUNDS) : 6}] -verbose
# this planner ends its ways on Metal1, which the detailed router refuses
set l2 [[[ord::get_db] getTech] findLayer Metal2]
foreach {name n} [array get again] {
    foreach g [$n getGuides] {
        if {[[$g getLayer] getName] ne "Metal1"} continue
        odb::dbGuide_create $n $l2 $l2 [$g getBox] 0; odb::dbGuide_destroy $g
    }
}
puts "untangle: [array size again] nets planned again, $through of them only pass through; planned length $before -> [length] mm"
write_db $::env(OUT)
