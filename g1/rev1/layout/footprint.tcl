# The pad ring: IHP's pads and 70 um bond pads around the core, in the order of
# layout/padring.tcl. The ring is cut into parts with their own pad supply. IHP has no cell
# for such a cut, so 20 um stay empty there: pad supply, pad ground and the pads' core
# supply rails end on both sides, and every part has its own supply pads.
source $::env(REV1)/layout/padring.tcl
set gap 20
set seal [expr {$::env(IO_BONDPAD_SIZE) + $::env(IO_SEALRING_OFFSET)}]
make_fake_io_site -name IOLibSite -width 1 -height $::env(IO_LENGTH)
make_fake_io_site -name IOLibCSite -width $::env(IO_LENGTH) -height $::env(IO_LENGTH)
make_io_sites -horizontal_site IOLibSite -vertical_site IOLibSite -corner_site IOLibCSite -offset $seal

set block [ord::get_db_block]; set um [$block getDbUnitsPerMicron]
set die [$block getDieArea]
# core supply on every pad, pad supply by part of the ring
foreach side {WEST EAST NORTH SOUTH} {
    foreach {part pads} [set ring_$side] {
        foreach p $pads { add_global_connection -net $ring_supply($part) -inst_pattern "^${p}\$" -pin_pattern {^iovdd$} -power }
    }
}
add_global_connection -net VDD -pin_pattern {^vdd$} -power
add_global_connection -net VSS -pin_pattern {^vss$} -ground
add_global_connection -net IOVSS -pin_pattern {^iovss$} -ground

set cuts {}
foreach side {WEST EAST NORTH SOUTH} {
    set parts [set ring_$side]
    set along [expr {$side in {NORTH SOUTH} ? [$die dx] : [$die dy]}]
    set from [expr {$seal + $::env(IO_LENGTH)}]
    set to [expr {floor(double($along) / $um) - $from}]
    # the corners belong to the west and east side, so north and south are cut at both ends
    if {$side in {NORTH SOUTH}} { lappend cuts [list $side $from]; set from [expr {$from + $gap}]; set to [expr {$to - $gap}]; lappend cuts [list $side $to] }
    set n 0; foreach {part pads} $parts { incr n [llength $pads] }
    set k [expr {[llength $parts] / 2}]
    # the free space, spread over the places between two pads of one part and at the outer ends
    set free [expr {$to - $from - 80 * $n - $gap * ($k - 1)}]
    if {$free < 0} { error "side $side: pads do not fit, $free um" }
    set places [expr {$n - $k}]
    puts "ring $side: $n pads, [format %.1f [expr {double($free) / $places}]] um between them"
    set x $from; set i 0; set used 0
    foreach {part pads} $parts {
        if {$x > $from} { lappend cuts [list $side $x]; set x [expr {$x + $gap}] }
        set first 1
        foreach p $pads {
            if {!$first} { incr i; set want [expr {int($free * $i / $places)}]; set x [expr {$x + $want - $used}]; set used $want }
            place_pad -row IO_$side -location $x $p
            set x [expr {$x + 80}]; set first 0
        }
    }
}
place_corners sg13g2_Corner
foreach side {WEST EAST NORTH SOUTH} { place_io_fill -row IO_$side {*}[regexp -all -inline {\S+} $::env(IO_FILLER_CELLS)] }
# take the fillers out of the cuts again
set out 0
foreach i [$block getInsts] {
    if {![string match "sg13g2_Filler*" [[$i getMaster] getName]]} { continue }
    set b [$i getBBox]
    set x [expr {([$b xMin] + [$b xMax]) / 2.0 / $um}]; set y [expr {([$b yMin] + [$b yMax]) / 2.0 / $um}]
    set w [expr {double([$die xMax]) / $um}]; set h [expr {double([$die yMax]) / $um}]; set deep [expr {$seal + $::env(IO_LENGTH)}]
    set side [expr {$y < $deep ? "SOUTH" : $y > $h - $deep ? "NORTH" : $x < $deep ? "WEST" : "EAST"}]
    set at [expr {$side in {NORTH SOUTH} ? $x : $y}]
    foreach c $cuts { if {[lindex $c 0] eq $side && $at > [lindex $c 1] && $at < [lindex $c 1] + $gap} { odb::dbInst_destroy $i; incr out; break } }
}
puts "ring: [llength $cuts] cuts, $out fillers taken out"
connect_by_abutment
place_bondpad -bond $::env(IO_BONDPAD_NAME) pad_* -offset "5.0 -$::env(IO_BONDPAD_SIZE)"
place_bondpad -bond $::env(IO_BONDPAD_NAME) pwr_* -offset "5.0 -$::env(IO_BONDPAD_SIZE)"
remove_io_rows
