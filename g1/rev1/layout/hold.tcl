# openroad -exit layout/hold.tcl: puts delay cells in front of the pins listed in PINS (lines of
# "pin<TAB>number of cells") of the finished wiring ODB, wires them, repairs the antennas and
# writes OUT. All other wires stay, except where they are in the way. REWIRE = file with the
# names of more nets whose wires no longer fit their cells (after repair_timing) and are drawn new.
read_db $::env(ODB)
set block [ord::get_db_block]; set db [ord::get_db]
read_liberty $::env(PLATFORM_DIR)/lib/sg13g2_stdcell_typ_1p20V_25C.lib
foreach l {Metal2 Metal3 Metal4 Metal5} { set_global_routing_layer_adjustment $l 0.05 }
set_routing_layers -signal Metal2-Metal5
global_route -start_incremental -allow_congestion
if {[info exists ::env(REWIRE)]} {
    set f [open $::env(REWIRE)]
    while {[gets $f line] >= 0} {
        set net [$block findNet $line]
        if {$net eq "NULL"} { error "no net $line" }
        if {[$net getWire] ne "NULL"} { odb::dbWire_destroy [$net getWire] }
    }
}
set f [open $::env(PINS)]; set n 0
while {[gets $f line] >= 0} {
    lassign [split $line "\t"] pin count
    set cut [string last / $pin]
    set inst [$block findInst [string range $pin 0 $cut-1]]
    if {$inst eq "NULL"} { set inst [$block findInst [string map {\[ \\\[ \] \\\]} [string range $pin 0 $cut-1]]] }
    if {$inst eq "NULL"} { error "no cell for $pin" }
    set t [$inst findITerm [string range $pin $cut+1 end]]
    if {$t eq "NULL"} { error "no pin $pin" }
    set net [$t getNet]; lassign [$t getAvgXY] ok x y
    if {[$net getWire] ne "NULL"} { odb::dbWire_destroy [$net getWire] }
    $t disconnect
    for {set k 0} {$k < $count} {incr k} {
        set d [odb::dbInst_create $block [$db findMaster sg13g2_dlygate4sd3_1] early_$n]
        $d setLocation [expr {int($x)}] [expr {int($y)}]; $d setPlacementStatus PLACED
        set new [odb::dbNet_create $block early_net_$n]; incr n
        foreach p {VDD VSS} { [$d findITerm $p] connect [$block findNet $p] }
        [$d findITerm A] connect $net; [$d findITerm X] connect $new
        set net $new
    }
    $t connect $net
}
puts "hold: $n delay cells"
detailed_placement
check_placement -verbose
global_route -end_incremental -allow_congestion
# where a wire may land on a pin has to be found without the wires, or some pins of the memories
# count as blocked and the router gives up hours later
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
if {[info exists ::env(ANTENNAS)]} { repair_antennas -iterations $::env(ANTENNAS) }
check_antennas -report_file $::env(OUT).antennas
puts "hold: wiring complete [design_is_routed]"
write_db $::env(OUT)
