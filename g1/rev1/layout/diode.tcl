# openroad -exit layout/diode.tcl: puts antenna diodes straight under Metal2 wires that are already
# there, so that no wire changes: the last way out when layout/eco.tcl leaves a few pins over the
# limit. SPOTS = "net<TAB>x<TAB>y", lower left corner of the diode in a free place, 0.48 um left of
# the wire (nm). It must be the piece of Metal2 that ends at the pin: what is joined to it
# only through higher layers does not help while Metal2 is etched. ODB in, OUT out.
read_db $::env(ODB)
set block [ord::get_db_block]; set db [ord::get_db]; set tech [$db getTech]
set f [open $::env(SPOTS)]; set rows [split [string trim [read $f]] \n]; close $f
set orient {}
foreach row [$block getRows] { set b [$row getBBox]; dict set orient [$b yMin] [$row getOrient] }
set n 0; set nets {}
foreach row $rows {
    lassign [split $row "\t"] name x y
    set net [$block findNet $name]
    if {$net eq "NULL"} { error "no net $name" }
    while {[$block findInst under_$n] ne "NULL"} { incr n }
    set d [odb::dbInst_create $block [$db findMaster sg13g2_antennanp] under_$n]
    set o [dict get $orient $y]
    $d setOrient $o; $d setLocation $x $y; $d setPlacementStatus PLACED
    foreach p {VDD VSS} { if {[$d findITerm $p] ne "NULL"} { [$d findITerm $p] connect [$block findNet $p] } }
    [$d findITerm A] connect $net
    # the upper part of the pin, 2.38 um above the foot of the cell
    set vy [expr {$o eq "R0" ? $y + 2380 : $y + 3780 - 2380}]
    set e [odb::dbWireEncoder]
    $e append [$net getWire]
    $e newPath [$tech findLayer Metal2] ROUTED
    $e addPoint [expr {$x + 480}] $vy 0
    $e addTechVia [$tech findVia Via1_YY]
    $e end
    lappend nets $name
    puts "diode: under_$n $o at $x $y, via at [expr {$x + 480}] $vy on $name"
}
# no other cell in the place, which check_placement would only call an overlap
foreach i [$block getInsts] {
    set b [$i getBBox]
    foreach row $rows {
        lassign [split $row "\t"] name x y
        if {[$b xMin] < $x + 1440 && [$b xMax] > $x && [$b yMin] < $y + 3780 && [$b yMax] > $y
            && ![string match under_* [$i getName]]} { error "[$i getName] is in the way at $x $y" }
    }
}
# the lanes between the memories are blocked for cells (macros.tcl), though rows and supply rails run
# through them: open the blockage exactly where a diode stands
foreach row $rows {
    lassign [split $row "\t"] name x y; set X [expr {$x + 1440}]; set Y [expr {$y + 3780}]
    foreach k [$block getBlockages] {
        set b [$k getBBox]
        set x0 [$b xMin]; set y0 [$b yMin]; set x1 [$b xMax]; set y1 [$b yMax]
        if {$x0 >= $X || $x1 <= $x || $y0 >= $Y || $y1 <= $y} { continue }
        odb::dbBlockage_destroy $k
        foreach r [list [list $x0 $y0 $x1 $y] [list $x0 $Y $x1 $y1] [list $x0 $y $x $Y] [list $X $y $x1 $Y]] {
            lassign $r a b c d
            if {$a < $c && $b < $d} { odb::dbBlockage_create $block $a $b $c $d }
        }
        puts "diode: opened the blockage $x0 $y0 $x1 $y1"
    }
}
check_placement -verbose
foreach name [lsort -unique $nets] { puts "diode: $name"; check_antennas -net $name }
puts "diode: wiring complete [design_is_routed]"
write_db $::env(OUT)
