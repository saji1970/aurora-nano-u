# openroad -exit layout/netlist.tcl: writes the flat netlist of database ODB to OUT for layout/same.py
read_db $::env(ODB)
set f [open $::env(OUT) w]
set block [ord::get_db_block]
foreach inst [$block getInsts] {
    set line "[$inst getName]\t[[$inst getMaster] getName]"
    foreach t [$inst getITerms] {
        set io [$t getIoType]
        set sig [$t getSigType]
        if {$sig eq "POWER" || $sig eq "GROUND"} continue
        set net [$t getNet]
        append line "\t[expr {$io eq "INPUT" ? "<" : ">"}][[$t getMTerm] getName]=[expr {$net eq "NULL" ? "-" : [$net getId]}]"
    }
    puts $f $line
}
foreach t [$block getBTerms] {
    set net [$t getNet]
    if {[$t getSigType] ni {POWER GROUND}} { puts $f "port [$t getName]\t[$t getIoType]\t[expr {$net eq "NULL" ? "-" : [$net getId]}]" }
}
close $f
