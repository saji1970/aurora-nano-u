# The supply of the memory cells (VDDARRAY!) of the 64 x 64 blocks. It enters on strips only 19 um
# high, and of the Metal5 straps that pdn.tcl lays every 15 um in turn for VDD and VSS only a VSS
# one crosses them: the cells had no supply. The power check after the wiring found it.
# Here every block gets one more VDD strap over these strips, a copy of the strap above it with
# its vias. Runs after the power grid (POST_PDN_TCL), or on a finished layout, where the
# place is free of wires: ODB=... OUT=... openroad -exit layout/flat_power.tcl
if {[info exists ::env(OUT)]} { read_db $::env(ODB) }
set block [ord::get_db_block]; set um [$block getDbUnitsPerMicron]
set from 25360; set to 5600          ;# bottom of the strap to copy and of the new one, nm above the block's edge
set boxes {}
foreach sw [[$block findNet VDD] getSWires] { foreach s [$sw getWires] { lappend boxes [list $sw $s [$s xMin] [$s yMin] [$s xMax] [$s yMax]] } }
foreach i [$block getInsts] {
    if {[[$i getMaster] getName] ne "RM_IHPSG13_1P_64x64_c2_bm_bist"} continue
    if {[$i getOrient] ne "MX"} { error "flat_power.tcl: [$i getName] is not MX" }
    set b [$i getBBox]; set lo [expr {[$b yMin] + $from * $um / 1000}]; set dy [expr {($to - $from) * $um / 1000}]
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
if {[info exists ::env(OUT)]} {
    check_power_grid -net VDD
    check_power_grid -net VSS
    write_db $::env(OUT)
}
