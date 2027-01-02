# The supply of the memory cells (VDDARRAY!) of the 64 x 64 blocks. It enters on strips only 19 um
# high, and of the Metal5 straps that pdn.tcl lays every 15 um in turn for VDD and VSS only a VSS
# one crosses them: the cells had no supply. The power check after the wiring found it.
# Here every block gets one more VDD strap over these strips, a copy of the strap above it with
# its vias. Runs after the power grid (POST_PDN_TCL), or on a finished layout, where the
# place is free of wires: ODB=... OUT=... openroad -exit layout/flat_power.tcl
if {[info exists ::env(OUT)]} { read_db $::env(ODB) }
set block [ord::get_db_block]; set um [$block getDbUnitsPerMicron]
# bottom of the strap to copy and of the new one, nm above the block's edge
array set from {MX 25360 R0 37000}; array set to {MX 5600 R0 56760}
set boxes {}
foreach sw [[$block findNet VDD] getSWires] { foreach s [$sw getWires] { lappend boxes [list $sw $s [$s xMin] [$s yMin] [$s xMax] [$s yMax]] } }
foreach i [$block getInsts] {
    if {[[$i getMaster] getName] ne "RM_IHPSG13_1P_64x64_c2_bm_bist"} continue
    if {![info exists to([$i getOrient])]} { error "flat_power.tcl: [$i getName] is not MX or R0" }
    set b [$i getBBox]; set lo [expr {[$b yMin] + $from([$i getOrient]) * $um / 1000}]; set dy [expr {($to([$i getOrient]) - $from([$i getOrient])) * $um / 1000}]
    set straps 0; set vias 0
    foreach s $boxes {
        lassign $s sw box x0 y0 x1 y1
        if {$x0 < [$b xMin] || $x1 > [$b xMax] || $y0 < $lo || $y1 > $lo + 2 * $um} continue
        if {[$box isVia]} {
            lassign [$box getViaXY] x y
            set via [$box getBlockVia]; if {$via eq "NULL"} { set via [$box getTechVia] }
            odb::dbSBox_create $sw $via $x [expr {$y + $dy}] STRIPE; incr vias
        } elseif {[[$box getTechLayer] getName] eq "Metal5"} {
            odb::dbSBox_create $sw [$box getTechLayer] $x0 [expr {$y0 + $dy}] $x1 [expr {$y1 + $dy}] STRIPE; incr straps
        }
    }
    puts "flat_power: [$i getName] $straps strap, $vias vias"
    if {$straps != 1 || $vias < 64} { error "flat_power.tcl: no strap to copy over [$i getName]" }
}
# Every supply strip of every memory block must have a via to the grid
set vias {}
foreach n {VDD VSS} { foreach sw [[$block findNet $n] getSWires] { foreach s [$sw getWires] {
    if {![$s isVia]} continue
    set v [$s getBlockVia]; if {$v eq "NULL"} { set v [$s getTechVia] }
    if {[[$v getBottomLayer] getName] eq "Metal4"} { lassign [$s getViaXY] x y; dict lappend vias $n,[expr {$y / 200000}] [list $x $y] }
} } }
set blocks 0; set strips 0; set open 0
foreach i [$block getInsts] {
    if {![[$i getMaster] isBlock]} continue
    incr blocks
    foreach t [$i getITerms] {
        if {[$t getSigType] ni {POWER GROUND}} continue
        set n [[$t getNet] getName]
        foreach g [$t getGeometries] {
            lassign $g layer r
            if {[$layer getName] ne "Metal4"} continue
            incr strips; set found 0
            for {set k [expr {[$r yMin] / 200000}]} {$k <= [$r yMax] / 200000 && !$found} {incr k} {
                if {![dict exists $vias $n,$k]} continue
                foreach v [dict get $vias $n,$k] { lassign $v x y; if {$x > [$r xMin] && $x < [$r xMax] && $y > [$r yMin] && $y < [$r yMax]} { set found 1; break } }
            }
            if {!$found} { incr open; if {$open <= 10} { puts "flat_power: no via on [$i getName] [[$t getMTerm] getName] [expr {[$r xMin]/1000.0}] [expr {[$r yMin]/1000.0}] [expr {[$r yMax]/1000.0}]" } }
        }
    }
}
puts "flat_power: $blocks memory blocks, $strips supply strips, $open without a via"
if {$open} { error "flat_power.tcl: supply strips without a via" }
if {[info exists ::env(OUT)]} {
    check_power_grid -net VDD
    check_power_grid -net VSS
    write_db $::env(OUT)
}
