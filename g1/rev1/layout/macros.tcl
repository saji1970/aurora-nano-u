# Places the 45 memory blocks. The flow's own placer stacks them with lanes too narrow
# for their wires. Here: one row at the bottom edge and one at the top, pins towards the
# middle; a second row at the bottom with gaps for the wires of the first; the rest in
# columns at the left and right edge, open to the middle. Data cache at the bottom,
# instruction cache at the top, image block at the left, USB at the right, above it the
# NPU2: its picture memory (4 large blocks) in facing pairs, its weights (8 flat ones) in one column above.
set block [ord::get_db_block]
set sram {}
foreach i [$block getInsts] { if {[[$i getMaster] isBlock]} { lappend sram [list [$i getName] $i] } }
proc pick {pattern} {
    set r {}
    foreach s [lsort -dictionary -index 0 $::sram] { if {[regexp $pattern [lindex $s 0]]} { lappend r [lindex $s 1] } }
    return $r
}
proc put {inst x y orient} {
    # The pins are 0.26 um high, at the block's edge. Where a line of the router's 7.2 um grid went through them, it found
    # "no access point" and gave up after hours (DRT-1231): move such a block up by less than 1 um
    set pin [expr {$orient eq "R0" ? $y : $y + [h $inst] - 0.26}]
    set off [expr {fmod($pin + 0.5, 7.2)}]
    if {$off < 0.76} { set y [expr {$y + 0.76 - $off}]; puts "[$inst getName] moved up by [format %.2f [expr {0.76 - $off}]] um" }
    place_macro -macro_name [$inst getName] -location [list $x $y] -orientation $orient
}
set um [$block getDbUnitsPerMicron]
set core [$block getCoreArea]
foreach {v m} {x0 xMin y0 yMin x1 xMax y1 yMax} { set $v [expr {[$core $m] / double($um)}] }
proc w {i} { expr {[[$i getMaster] getWidth] / double($::um)} }
proc h {i} { expr {[[$i getMaster] getHeight] / double($::um)} }
set edge 12; set lane 130

# keeps the cells out of a rectangle (um), so that its wires fit
proc keep_free {x0 y0 x1 y1} {
    odb::dbBlockage_create $::block {*}[lmap v [list $x0 $y0 $x1 $y1] { expr {int($v * $::um)} }]
}

# keeps the cells out of the lane above a block at x, y. Else the placer fills the lanes with logic, and its wires all
# squeeze past the corners of the blocks. layout/clock_ends.tcl opens the lanes again after the placement
proc keep_lane {i x y} { keep_free $x [expr {$y + [h $i] + 1}] [expr {$x + [w $i]}] [expr {$y + [h $i] + $::lane - 1}] }

# The narrow strips between the blocks and the supply ring stay closed: from there, wires lead only over a block or round it
foreach {a b c d} [list $x0 $y0 $x1 [expr {$y0 + $edge}]  $x0 [expr {$y1 - $edge}] $x1 $y1 \
                        $x0 [expr {$y0 + $edge}] [expr {$x0 + $edge}] [expr {$y1 - $edge}] \
                        [expr {$x1 - $edge}] [expr {$y0 + $edge}] $x1 [expr {$y1 - $edge}]] { keep_free $a $b $c $d }

# a row over the full width; y is the bottom of the blocks (pins up, MX) or their top (pins down, R0)
proc row {insts y orient} {
    set sum 0; foreach i $insts { set sum [expr {$sum + [w $i]}] }
    set gap [expr {($::x1 - $::x0 - 2 * $::edge - $sum) / ([llength $insts] - 1)}]
    puts "row at $y: gaps of [format %.0f $gap] um"
    set x [expr {$::x0 + $::edge}]
    foreach i $insts {
        put $i $x [expr {$orient eq "R0" ? $y - [h $i] : $y}] $orient
        set x [expr {$x + [w $i] + $gap}]
        # The lanes to the next block are for wires: 1,300 cells in one of them left 450
        # places where the fine wiring found no way
        if {$i ne [lindex $insts end] && $gap < 200} {
            set b [$i getBBox]
            keep_free [expr {$x - $gap + 1}] [expr {[$b yMin] / double($::um)}] [expr {$x - 1}] [expr {[$b yMax] / double($::um)}]
        }
    }
}
set dd [pick {i_dcache.*data_sram}]; set dt [pick {i_dcache.*dir_sram}]
set id [pick {i_icache.*data_sram}]; set it [pick {i_icache.*dir_sram}]
set yb [expr {$y0 + $edge}]
# Four blocks in a row, not six: the wires of the first row have to pass the second, and through gaps of 119 um
# they did not fit once the test circuits were in
row [lrange $dd 0 3] $yb MX
foreach i [lrange $dd 0 3] { keep_lane $i [expr {[[$i getBBox] xMin] / double($um)}] $yb }
row [lrange $dd 4 7] [expr {$yb + 191.34 + $lane}] MX
# The two at the edges have another block above them: the cells that settled in these lanes left 1,100 places without a way
foreach i [list [lindex $dd 4] [lindex $dd 7]] { keep_lane $i [expr {[[$i getBBox] xMin] / double($um)}] [expr {$yb + 191.34 + $lane}] }
row [concat [lrange $id 0 1] [lrange $it 0 1] [lrange $id 2 3]] [expr {$y1 - $edge}] R0
set y [expr {$yb + 2 * (191.34 + $lane)}]
# The tags all in one column at the edge: in two columns the wires of the inner one did not fit between its blocks
foreach i [concat [lrange $dt 4 7] [lrange $dt 0 3]] { put $i [expr {$x0 + $edge}] $y MX; keep_lane $i [expr {$x0 + $edge}] $y; set y [expr {$y + [h $i] + $lane}] }
set y [expr {$y + 100}]
foreach i [concat [pick {u_image}] [pick {u_npu/.*wmem}]] { put $i [expr {$x0 + $edge}] $y MX; keep_lane $i [expr {$x0 + $edge}] $y; set y [expr {$y + [h $i] + $lane}] }
set left $y
set y [expr {$y1 - $edge - 191.34 - $lane}]
foreach i [lrange $it 2 3] { put $i [expr {$x0 + $edge}] [expr {$y - [h $i]}] R0; keep_lane $i [expr {$x0 + $edge}] [expr {$y - [h $i]}]; set y [expr {$y - [h $i] - $lane}] }
# The shared TLB, where the CPU's address translation settles: the tags in what is left of the column, evenly, the
# entries under the instruction cache
set tt [pick {i_shared_tlb.*tag_sram}]; set te [pick {i_shared_tlb.*pte_sram}]
if {[llength $tt] != 2 || [llength $te] != 2} { error "shared TLB: memories missing" }
set gap [expr {($y + $lane - $left - 2 * [h [lindex $tt 0]] + $lane) / 3.0}]; puts "shared TLB: lanes of [format %.0f $gap] um"
set y [expr {$left - $lane + $gap}]
foreach i $tt { put $i [expr {$x0 + $edge}] $y MX; keep_free [expr {$x0 + $edge}] [expr {$y + [h $i] + 1}] [expr {$x0 + $edge + [w $i]}] [expr {$y + [h $i] + $gap - 1}]; set y [expr {$y + [h $i] + $gap}] }
foreach i $te over [list [lindex $id 1] [lindex $it 0]] {
    set b [$over getBBox]; set x [expr {[$b xMin] / double($um)}]; set y [expr {[$b yMin] / double($um) - $lane - [h $i]}]
    put $i $x $y R0; keep_lane $i $x $y
}
set y [expr {$yb + 2 * (191.34 + $lane)}]
foreach i [pick {u_usb}] { put $i [expr {$x1 - $edge - [w $i]}] $y MX; set y [expr {$y + [h $i] + $lane}] }

set big [pick {u_npu2.*u_fmem}]; set flat [pick {u_npu2.*g_wb}]
if {[llength $big]} {
    set facing 280; set between 200; set y0n [expr {$y + 60}]
    foreach col {0 1} {
        set x [expr {$x1 - $edge - ($col + 1) * [w [lindex $big 0]] - $col * $between}]
        set y $y0n
        put [lindex $big [expr {2 * $col}]] $x $y MX
        set y [expr {$y + [h [lindex $big 0]] + $facing}]
        put [lindex $big [expr {2 * $col + 1}]] $x $y R0
        set y [expr {$y + [h [lindex $big 0]]}]
    }
    # No cells beside these blocks, in the channel between them and above them: with a lane of only 40 um to the first
    # weight memory and cells in it, 1,500 places at its two ends found no way
    set xc [expr {$x + [w [lindex $big 0]]}]
    foreach {a b} [list $y0n [expr {$y0n + [h [lindex $big 0]]}]  [expr {$y - [h [lindex $big 0]]}] $y] { keep_free [expr {$xc + 1}] $a [expr {$xc + $between - 1}] $b }
    keep_free [expr {$xc + $between}] [expr {$y + 1}] [expr {$x1 - $edge}] [expr {$y + $lane - 1}]
    # The channel between the facing blocks is for the cells at their pins. Without this, half of the cells there belonged to
    # the secure start and the CPU, and where the channel meets the gap between the blocks 1,200 places found no way.
    # A soft blockage only counts while the cells are spread: at most 40 % of the room there is theirs
    set b [odb::dbBlockage_create $block {*}[lmap v [list $x [expr {$y0n + [h [lindex $big 0]]}] [expr {$x1 - $edge}] [expr {$y - [h [lindex $big 0]]}]] { expr {int($v * $um)} }]]
    $b setSoft; $b setMaxDensity 40
    set y [expr {$y + $lane}]
    # The weights in one column at the edge, open to the middle: in two columns their logic sat
    # between them and its wires had no way past the blocks. The lanes between them carry about
    # 200 wires each, so the image block's memories moved to the left to make them wider
    set x [expr {$x1 - $edge - [w [lindex $flat 0]]}]; set top [expr {$y1 - $edge - 191.34 - 20}]
    set step [expr {($top - $y) / [llength $flat]}]
    # The placer filled the lanes with the engine's multipliers, whose wires then had only one way
    # out. Keep the lanes for the wires
    foreach i $flat {
        # The detailed router works in squares of 50.4 um. A block whose pins lie on the edge of one stopped every
        # later change of its wires: stay 6 um away
        set at $y; set off [expr {fmod($at + [h $i] + 6, 50.4) - 6}]
        if {abs($off) < 6} { set at [expr {$at + ($off < 0 ? -6 : 6) - $off}]; puts "NPU2: [$i getName] moved by [format %.1f [expr {$at - $y}]] um" }
        put $i $x $at MX; set top [expr {$at + [h $i]}]; set y [expr {$y + $step}]
        keep_free $x [expr {$top + 1}] [expr {$x1 - $edge}] [expr {$y - 1}]
    }
    puts "NPU2: from [format %.0f $y0n] to [format %.0f $y] um, top row starts at [format %.0f [expr {$y1 - $edge - 191.34}]]"
}

# The delay cells of the RAM bus are there for their delay. Placement starts with removing
# buffers, and took them for some: keep them. Their selectors stay free, or the wires that
# carry the setting could not get a buffer
set n 0
foreach i [$block getInsts] { if {[regexp {g_delay\W+\d+\W+u_d$} [$i getName]]} { $i setDoNotTouch 1; incr n } }
if {$n != 62} { error "RAM bus: $n delay cells instead of 62" }
