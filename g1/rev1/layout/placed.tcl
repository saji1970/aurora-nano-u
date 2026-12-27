# openroad -exit layout/placed.tcl: writes every cell of database ODB with its place and the nets
# at its pins to OUT, for layout/lvs.py
read_db $::env(ODB)
set out [open $::env(OUT) w]
puts $out "units\t[[ord::get_db_tech] getDbUnitsPerMicron]"
foreach i [[ord::get_db_block] getInsts] {
    set t [$i getTransform]; lassign [$t getOffset] x y
    set line "[$i getName]\t[[$i getMaster] getName]\t$x\t$y\t[$t getOrient]"
    foreach p [$i getITerms] {
        set n [$p getNet]
        append line "\t[[$p getMTerm] getName]=[expr {$n eq "NULL" ? "" : [$n getName]}]"
    }
    puts $out $line
}
close $out
