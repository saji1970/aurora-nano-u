# A cell that was moved a little after its net was planned can leave its pin outside the net's
# guides, and the router stops there although the wire is fine: lead the guides to the pin.
proc lead_guides {} {
    set tech [[ord::get_db] getTech]; set led 0
    set grid [[ord::get_db_block] getGCellGrid]; set xs [$grid getGridX]; set ys [$grid getGridY]
    set x0 [lindex $xs 0]; set y0 [lindex $ys 0]; set size [expr {[lindex $xs 1] - $x0}]
    foreach net [[ord::get_db_block] getNets] {
        array unset at; array set at {}      ;# the grid cells with a guide
        foreach g [$net getGuides] {
            set b [$g getBox]
            set last [expr {([$b yMax] - $y0 - 1) / $size}]
            for {set i [expr {([$b xMin] - $x0) / $size}]} {$i <= ([$b xMax] - $x0 - 1) / $size} {incr i} {
                for {set j [expr {([$b yMin] - $y0) / $size}]} {$j <= $last} {incr j} { set at($i,$j) 1 }
            }
        }
        if {![array size at]} continue
        foreach t [$net getITerms] {
            set b [$t getBBox]
            set i [expr {([$b xMin] + [$b xMax] - 2 * $x0) / 2 / $size}]
            set j [expr {([$b yMin] + [$b yMax] - 2 * $y0) / 2 / $size}]
            if {[info exists at($i,$j)]} continue
            # the middle of the pin may lie outside, but more than its edge has to be inside
            set in 0
            foreach px [list [expr {[$b xMin] + 200}] [expr {[$b xMax] - 200}]] {
                foreach py [list [expr {[$b yMin] + 200}] [expr {[$b yMax] - 200}]] {
                    if {$px >= [$b xMin] && $px <= [$b xMax] && $py >= [$b yMin] && $py <= [$b yMax]
                        && [info exists at([expr {($px - $x0) / $size}],[expr {($py - $y0) / $size}])]} { set in 1 }
                }
            }
            if {$in} continue
            set best {}
            foreach c [array names at] {
                lassign [split $c ,] ci cj; set far [expr {abs($ci - $i) + abs($cj - $j)}]
                if {$best eq {} || $far < [lindex $best 0]} { set best [list $far $ci $cj] }
            }
            lassign $best far ci cj
            set box [odb::new_Rect [expr {$x0 + min($i, $ci) * $size}] [expr {$y0 + min($j, $cj) * $size}] \
                [expr {$x0 + (max($i, $ci) + 1) * $size}] [expr {$y0 + (max($j, $cj) + 1) * $size}]]
            foreach l {Metal2 Metal3 Metal4} {
                set layer [$tech findLayer $l]
                odb::dbGuide_create $net $layer $layer $box 0
            }
            incr led
        }
    }
    puts "guides led to $led pins"
}
