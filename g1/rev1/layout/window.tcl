# openroad -exit layout/window.tcl: draws the missing wires of ODB (from layout/eco.tcl with STOP=1) when
# there are only a few, close to each other. The router wants the whole chip in memory and stops at
# pins that have nothing to do with the change. So this works in two calls:
#   STEP=route   removes everything far from the missing wires, routes the rest, writes CLIP
#   STEP=merge   takes the wires that differ in CLIP over into ODB, checks, writes OUT
# MARGIN = room around the missing wires in um (default 60).
proc missing {block} {
    set all {}
    foreach n [$block getNets] {
        if {[$n getSigType] in {POWER GROUND} || [$n isSpecial] || [$n getWire] ne "NULL"} continue
        if {[llength [$n getITerms]] + [llength [$n getBTerms]] > 1} { lappend all $n }
    }
    return $all
}
# where a wire runs, as text: every place where it starts, bends or changes layer.
# The router writes the same wire in another order.
proc shape {net} {
    set w [$net getWire]
    if {$w eq "NULL"} { return {} }
    set all {}
    set d [odb::dbWireDecoder]; $d begin $w
    while {[set op [$d next]] != $odb::dbWireDecoder_END_DECODE} {
        if {$op == $odb::dbWireDecoder_POINT || $op == $odb::dbWireDecoder_POINT_EXT} {
            lappend all "[lrange [$d getPoint] 0 1] [[$d getLayer] getName]"
        }
    }
    return [lsort -unique $all]
}
proc wire_box {w} {
    set d [odb::dbWireDecoder]; $d begin $w; set xs {}; set ys {}
    while {[set op [$d next]] != $odb::dbWireDecoder_END_DECODE} {
        if {$op == $odb::dbWireDecoder_POINT || $op == $odb::dbWireDecoder_POINT_EXT} {
            lassign [$d getPoint] x y; lappend xs $x; lappend ys $y
        }
    }
    return [odb::new_Rect [tcl::mathfunc::min {*}$xs] [tcl::mathfunc::min {*}$ys] [tcl::mathfunc::max {*}$xs] [tcl::mathfunc::max {*}$ys]]
}
if {$::env(STEP) eq "route"} {
    read_db $::env(ODB)
    set block [ord::get_db_block]
    set m [expr {([info exists ::env(MARGIN)] ? $::env(MARGIN) : 60) * 1000}]
    set boxes {}
    foreach n [missing $block] {
        set b [$n getTermBBox]
        puts "window: [$n getName] [$b xMin] [$b yMin] [$b xMax] [$b yMax], [llength [$n getITerms]] pins"
        lappend boxes [list [expr {[$b xMin] - $m}] [expr {[$b yMin] - $m}] [expr {[$b xMax] + $m}] [expr {[$b yMax] + $m}]]
    }
    proc near {b} {
        foreach w $::boxes {
            lassign $w x0 y0 x1 y1
            if {[$b xMin] <= $x1 && [$b xMax] >= $x0 && [$b yMin] <= $y1 && [$b yMax] >= $y0} { return 1 }
        }
        return 0
    }
    foreach x [concat [$block getInsts] [$block getNets]] { $x setDoNotTouch 0 }
    set kept 0; set gone 0; array set need {}
    foreach n [$block getNets] {
        if {[$n getSigType] in {POWER GROUND} || [$n isSpecial]} continue
        set w [$n getWire]
        # a wire can leave the box of its pins, but not far; only then look at the wire itself
        set b [$n getTermBBox]
        set hit [near [odb::new_Rect [expr {[$b xMin] - 100000}] [expr {[$b yMin] - 100000}] [expr {[$b xMax] + 100000}] [expr {[$b yMax] + 100000}]]]
        if {$hit && $w ne "NULL"} { set hit [near [wire_box $w]] }
        if {$hit} { incr kept; foreach t [$n getITerms] { set need([[$t getInst] getId]) 1 } } \
        else { odb::dbNet_destroy $n; incr gone }
    }
    foreach i [$block getInsts] {
        if {[near [$i getBBox]]} continue
        if {[info exists need([$i getId])]} continue
        foreach t [$i getITerms] { if {[$t getNet] ne "NULL"} { $t disconnect } }
        odb::dbInst_destroy $i
    }
    puts "window: $kept nets kept, $gone removed, [llength [$block getInsts]] cells left"
    set_routing_layers -signal Metal2-Metal5
    set wires {}
    foreach net [$block getNets] { if {[set w [$net getWire]] ne "NULL"} { $w detach; lappend wires $w $net } }
    pin_access -verbose 0
    foreach {w net} $wires { $w attach $net }
    detailed_route -output_drc $::env(CLIP).drc -verbose 1 -no_pin_access -droute_end_iter 64
    write_db $::env(CLIP)
} else {
    read_db $::env(ODB)
    set block [ord::get_db_block]
    set other [odb::dbDatabase_create]
    odb::read_db $other $::env(CLIP)
    set clip [[$other getChip] getBlock]
    set changed {}
    foreach c [$clip getNets] {
        if {[$c getSigType] in {POWER GROUND} || [$c isSpecial] || [$c getWire] eq "NULL"} continue
        set n [$block findNet [$c getName]]
        if {$n eq "NULL"} { error "no net [$c getName]" }
        if {[shape $c] eq [shape $n]} continue
        if {[$n getWire] ne "NULL"} { odb::dbWire_destroy [$n getWire] }
        set w [odb::dbWire_create $n]
        $w append [$c getWire]
        lappend changed [$n getName]; puts "window: [$n getName]"
    }
    puts "window: [llength $changed] nets taken over, [llength [missing $block]] still missing, wiring complete [design_is_routed]"
    write_db $::env(OUT)                 ;# good to go on with; the check of all antennas takes half an hour
    puts "window: written"
    check_antennas -report_file $::env(OUT).antennas
}
