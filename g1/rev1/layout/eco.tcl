# openroad -exit layout/eco.tcl: changes cells of the finished wiring ODB, wires the changes, repairs
# the antennas and writes OUT. All other wires stay, except where they are in the way. Changes
# are lists in files, all optional:
#   SIZES   "cell<TAB>new type"
#   REMOVE  clock or signal buffers to take out
#   CONNECT "pin<TAB>net" for an input that layout/same.py found on the wrong net
#   PINS    "pin<TAB>number of delay cells" to put in front of it
#   DIODES  pins that get a diode against the charge of long wires
#   REWIRE  more nets whose wires no longer fit their cells (layout/setup.tcl). Also the nets of a memory
#           whose pins the router calls "without access point": it works in squares of 7 x 7 grid cells,
#           and a wire that meets the pin just across the edge of a square stops it (DRT-1231)
# ANTENNAS = rounds of OpenROAD's own antenna repair, about an hour each.
read_db $::env(ODB)
set block [ord::get_db_block]; set db [ord::get_db]
read_liberty $::env(PLATFORM_DIR)/lib/sg13g2_stdcell_typ_1p20V_25C.lib
foreach l {Metal2 Metal3 Metal4 Metal5} { set_global_routing_layer_adjustment $l 0.05 }
set_routing_layers -signal Metal2-Metal5
# A cell that was moved a little after its net was planned can leave its pin outside the net's
# guides, and the router stops there although the wire is fine: lead the guides to the pin.
proc lead_guides {} {
    set tech [$::db getTech]; set led 0
    set grid [$::block getGCellGrid]; set xs [$grid getGridX]; set ys [$grid getGridY]
    set x0 [lindex $xs 0]; set y0 [lindex $ys 0]; set size [expr {[lindex $xs 1] - $x0}]
    foreach net [$::block getNets] {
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
    puts "eco: guides led to $led pins"
}
proc lines {name} { # of the file in this variable
    if {![info exists ::env($name)]} { return {} }
    set f [open $::env($name)]; set all [split [string trim [read $f]] \n]; close $f; return $all
}
proc cell {name} {
    set i [$::block findInst $name]
    if {$i eq "NULL"} { set i [$::block findInst [string map {\[ \\\[ \] \\\]} $name]] }
    if {$i eq "NULL"} { error "no cell $name" }
    return $i
}
proc pin {name} {
    set cut [string last / $name]
    set t [[cell [string range $name 0 $cut-1]] findITerm [string range $name $cut+1 end]]
    if {$t eq "NULL"} { error "no pin $name" }
    return $t
}
proc unwire {net} { if {[$net getWire] ne "NULL"} { odb::dbWire_destroy [$net getWire] } }
proc add {type name t} { # a new cell at the place of pin t
    set c [odb::dbInst_create $::block [$::db findMaster $type] $name]
    lassign [$t getAvgXY] ok x y
    $c setLocation [expr {int($x)}] [expr {int($y)}]; $c setPlacementStatus PLACED
    foreach p {VDD VSS} { [$c findITerm $p] connect [$::block findNet $p] }
    return $c
}
global_route -start_incremental -allow_congestion
foreach name [lines REWIRE] {
    set net [$block findNet $name]
    if {$net eq "NULL"} { error "no net $name" }
    unwire $net
}
foreach line [lines SIZES] {
    lassign [split $line "\t"] name type
    set c [cell $name]
    if {![$c swapMaster [$db findMaster $type]]} { error "$name cannot become $type" }
    foreach t [$c getITerms] { set net [$t getNet]; if {$net ne "NULL" && [$net getSigType] ni {POWER GROUND}} { unwire $net } }
}
foreach name [lines REMOVE] {
    set c [cell $name]; set in [[$c findITerm A] getNet]; set out [[$c findITerm X] getNet]
    unwire $in; unwire $out
    foreach t [$out getITerms] { if {![$t isOutputSignal]} { $t disconnect; $t connect $in } }
    odb::dbInst_destroy $c; odb::dbNet_destroy $out
}
foreach line [lines CONNECT] {
    lassign [split $line "\t"] name to
    set t [pin $name]; set net [$block findNet $to]
    if {$net eq "NULL"} { error "no net $to" }
    unwire [$t getNet]; unwire $net
    $t disconnect; $t connect $net
}
# names must not meet those of an earlier run
set run 0; while {[$block findInst early_${run}_0] ne "NULL" || ($run == 0 && [$block findInst early_0] ne "NULL")} { incr run }
set n 0
foreach line [lines PINS] {
    lassign [split $line "\t"] name count
    set t [pin $name]; set net [$t getNet]
    unwire $net; $t disconnect
    for {set k 0} {$k < $count} {incr k} {
        set d [add sg13g2_dlygate4sd3_1 early_${run}_$n $t]
        set new [odb::dbNet_create $block early_net_${run}_$n]; incr n
        # still a clock's net, so that later steps treat it as one
        $new setSigType [$net getSigType]
        [$d findITerm A] connect $net; [$d findITerm X] connect $new
        set net $new
    }
    $t connect $net
}
set k 0
foreach name [lines DIODES] {
    set t [pin $name]; unwire [$t getNet]
    [[add sg13g2_antennanp charge_${run}_$k $t] findITerm A] connect [$t getNet]; incr k
}
puts "eco: [llength [lines SIZES]] sizes, [llength [lines CONNECT]] pins reconnected, [llength [lines REMOVE]] buffers removed, $n delay cells, $k diodes"
# every other cell stays where it is: pushed aside, it would change the timing of its own wires, and
# the router stops at nets whose cells moved
set held {}
foreach c [$block getInsts] {
    if {[$c getPlacementStatus] eq "PLACED" && ![regexp "^(early|charge)_${run}_" [$c getName]]} {
        $c setPlacementStatus FIRM; lappend held $c
    }
}
detailed_placement
check_placement -verbose
foreach c $held { $c setPlacementStatus PLACED }
global_route -end_incremental -allow_congestion
lead_guides
# STOP = only this far: for a few local changes layout/window.tcl draws the wires in minutes
if {[info exists ::env(STOP)]} { write_db $::env(OUT); puts "eco: stopped before the wiring"; exit }
# where a wire may land on a pin is worked out for the new cells too, and without the wires, or some
# pins of the memories count as blocked and the router gives up hours later
set wires {}
foreach net [$block getNets] {
    if {[set w [$net getWire]] ne "NULL"} { $w detach; lappend wires $w $net }
}
pin_access -verbose 0
foreach {w net} $wires { $w attach $net }
set args "-output_drc $::env(OUT).drc -verbose 1 -no_pin_access"
detailed_route {*}$args -droute_end_iter 6
write_db $::env(OUT).part             ;# if one of the last conflicts stops the router
detailed_route {*}$args -droute_end_iter 64
write_db $::env(OUT).part             ;# the antenna repair can take longer than all of this
if {[info exists ::env(ANTENNAS)]} { repair_antennas -iterations $::env(ANTENNAS) }
check_antennas -report_file $::env(OUT).antennas
puts "eco: wiring complete [design_is_routed]"
write_db $::env(OUT)
