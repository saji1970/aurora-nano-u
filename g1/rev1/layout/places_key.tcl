# openroad -exit layout/places_key.tcl: where each bit of the key sits in database ODB, to OUT for layout/key.py
read_db $::env(ODB)
set um [[ord::get_db_tech] getDbUnitsPerMicron]; set f [open $::env(OUT) w]; set n 0
foreach i [[ord::get_db_block] getInsts] {
    if {[[$i getMaster] getName] ne "aurora_keybit"} continue
    if {![regexp {g_key[^0-9]*([0-9]+)} [$i getName] all bit]} { error "a key cell without a number: [$i getName]" }
    set b [$i getBBox]; incr n
    puts $f "$bit [expr {double([$b xMin]) / $um}] [expr {double([$b yMin]) / $um}] [$i getOrient]"
}
close $f; puts "places_key: $n bits"
