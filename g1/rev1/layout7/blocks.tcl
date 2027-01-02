# layout7/or.sh layout7/blocks.tcl STAGE OUT=file: place and size of every cell in um, for layout7/blocks.py
read_db $::env(ODB)
set b [ord::get_db_block]; set f [open $::env(OUT) w]; set box [$b getDieArea]; set u [expr {double([$b getDbUnitsPerMicron])}]
puts $f "die\t-\t0\t0\t[expr {[$box dx] / $u}]\t[expr {[$box dy] / $u}]"
foreach i [$b getInsts] {
    set m [$i getMaster]; if {[regexp {^(TAPCELL|FILLER|DECAP)} [$m getName]]} continue
    set x [$i getBBox]; puts $f "[$i getName]\t[$m getName]\t[expr {[$x xMin] / $u}]\t[expr {[$x yMin] / $u}]\t[expr {[$x getDX] / $u}]\t[expr {[$x getDY] / $u}]"
}
close $f
