# openroad -exit layout/spots.tcl: finds places for layout/diode.tcl. REPORT = the list of check_antennas, or PINS =
# a file of pins; ODB in, OUT = "net<TAB>x<TAB>y" for every pin that has a vertical Metal2 wire of its own over
# a free place of a row. Pins without one are named: they need layout/eco.tcl.
read_db $::env(ODB)
set block [ord::get_db_block]
set f [open $::env([expr {[info exists ::env(PINS)] ? "PINS" : "REPORT"}])]; set pins {}; set pin {}
while {[gets $f line] >= 0} {
    if {[info exists ::env(PINS)]} { lappend pins [string trim $line]; continue }
    regexp {^\s*Pin: *(\S+)} $line - pin
    if {[string match *VIOL* $line] && $pin ni $pins} { lappend pins $pin }
}
close $f
set rows {}
foreach r [$block getRows] { set b [$r getBBox]; lappend rows [list [$b yMin] [$b xMin] [$b xMax]] }
array set taken {}
foreach c [$block getInsts] {
    if {![$c isPlaced] || [regexp {fill|decap} [[$c getMaster] getName]]} continue
    set b [$c getBBox]
    if {[$b yMax] - [$b yMin] > 3780} { lappend big [list [$b xMin] [$b yMin] [$b xMax] [$b yMax]] } else { lappend taken([$b yMin]) [list [$b xMin] [$b xMax]] }
}
proc metal2 {net} {      ;# its pieces of Metal2: x0 y0 x1 y1
    set d [odb::dbWireDecoder]; $d begin [$net getWire]; set r {}; set last {}
    while {[set op [$d next]] != $odb::dbWireDecoder_END_DECODE} {
        if {$op == $odb::dbWireDecoder_PATH || $op == $odb::dbWireDecoder_JUNCTION || $op == $odb::dbWireDecoder_SHORT || $op == $odb::dbWireDecoder_VWIRE} { set last {} }
        if {$op != $odb::dbWireDecoder_POINT && $op != $odb::dbWireDecoder_POINT_EXT} continue
        lassign [$d getPoint] x y; set l [[$d getLayer] getName]
        if {$l eq "Metal2"} {
            if {$last ne {} && [lindex $last 0] eq $l} { lassign $last - a b } else { set a $x; set b $y }
            lappend r [list [expr {min($a, $x)}] [expr {min($b, $y)}] [expr {max($a, $x)}] [expr {max($b, $y)}]]
        }
        set last [list $l $x $y]
    }
    return $r
}
proc meet {a b} { lassign $a p q r s; lassign $b t u v w; return [expr {$p <= $v && $t <= $r && $q <= $w && $u <= $s}] }
proc free {x y} {
    set in 0
    foreach r $::rows { lassign $r ry a b; if {$ry == $y && $a <= $x && $x + 1440 <= $b && ($x - $a) % 480 == 0} { set in 1; break } }
    if {!$in} { return 0 }
    if {[info exists ::taken($y)]} { foreach c $::taken($y) { lassign $c a b; if {$a < $x + 1440 && $b > $x} { return 0 } } }
    foreach c $::big { lassign $c a b c1 d; if {$a < $x + 1440 && $c1 > $x && $b < $y + 3780 && $d > $y} { return 0 } }
    return 1
}
set ys [lsort -integer -unique [lmap r $rows { lindex $r 0 }]]; set out [open $::env(OUT) w]; set n 0
foreach p $pins {
    set cut [string last / $p]; set t [[$block findInst [string range $p 0 $cut-1]] findITerm [string range $p $cut+1 end]]
    set net [$t getNet]; set b [$t getBBox]; set me [list [$b xMin] [$b yMin] [$b xMax] [$b yMax]]
    set rest [metal2 $net]; set mine {}; set grow [list $me]
    while {[llength $grow]} {
        set next {}; set left {}
        foreach s $rest { set hit 0; foreach g $grow { if {[meet $s $g]} { set hit 1; break } }; if {$hit} { lappend next $s } else { lappend left $s } }
        set mine [concat $mine $next]; set rest $left; set grow $next
    }
    set place {}
    foreach s $mine {
        lassign $s x0 y0 x1 y1; if {$x0 != $x1} continue
        foreach y $ys { if {$y < $y0 || $y + 3780 > $y1} continue; if {[free [expr {$x0 - 480}] $y]} { set place [list [expr {$x0 - 480}] $y]; break } }
        if {$place ne {}} break
    }
    if {$place eq {}} { puts "spots: none for $p, pieces [llength $mine], longest [tcl::mathfunc::max 0 {*}[lmap s $mine { expr {[lindex $s 3] - [lindex $s 1]} }]]"; continue }
    lassign $place x y; puts $out "[$net getName]\t$x\t$y"; lappend taken($y) [list $x [expr {$x + 1440}]]; incr n
}
close $out; puts "spots: $n of [llength $pins] pins"
