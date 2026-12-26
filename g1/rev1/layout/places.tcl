# openroad -exit layout/places.tcl: position of every cell of database ODB, to OUT for layout/picture.py
read_db $::env(ODB)
set f [open $::env(OUT) w]
set b [[ord::get_db_block] getDieArea]
puts $f "die\t[$b xMin]\t[$b yMin]\t[$b xMax]\t[$b yMax]"
foreach inst [[ord::get_db_block] getInsts] {
    set b [$inst getBBox]
    puts $f "[$inst getName]\t[$b xMin]\t[$b yMin]\t[$b xMax]\t[$b yMax]\t[[$inst getMaster] isBlock]"
}
close $f
