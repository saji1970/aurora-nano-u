# The test wiring of the chip (rtl/g1r1_selftest.sv): scan chains, clock switches with a test
# input, and the memory self test's wires. Runs right after synthesis (PRE_SYNTH_TCL), before
# the flow removes logic that leads nowhere. layout/scan.py makes the plan.
set ::block [ord::get_db_block]
set scan_dir $::env(RESULTS_DIR)
set ::env(OUT) $scan_dir/scan.netlist
proc scan_netlist {} {
    set f [open $::env(OUT) w]
    foreach inst [$::block getInsts] {
        set line "[$inst getName]\t[[$inst getMaster] getName]"
        foreach t [$inst getITerms] {
            if {[$t getSigType] in {POWER GROUND}} continue
            set net [$t getNet]
            append line "\t[expr {[$t getIoType] eq "INPUT" ? "<" : ">"}][[$t getMTerm] getName]=[expr {$net eq "NULL" ? "-" : [$net getId]}]"
        }
        puts $f $line
    }
    close $f
}
proc the_inst {n} { set i [$::block findInst $n]; if {$i eq "NULL"} { error "scan: no cell $n" }; return $i }
proc out_net {n} {
    set i [the_inst $n]
    foreach t [$i getITerms] { if {[$t getIoType] eq "OUTPUT" && [$t getSigType] ni {POWER GROUND}} break }
    set net [$t getNet]
    if {$net eq "NULL"} { set net [odb::dbNet_create $::block "scan_net_[incr ::scan_nets]"]; $t connect $net }
    return $net
}
proc pin {n p net} { set t [[the_inst $n] findITerm $p]; $t disconnect; $t connect $net }
# the same cell with more pins: OpenDB cannot exchange it in place
proc swap {n master} {
    set old [the_inst $n]; set nets {}
    foreach t [$old getITerms] { if {[$t getNet] ne "NULL"} { lappend nets [[$t getMTerm] getName] [$t getNet] } }
    set m [[ord::get_db] findMaster $master]
    if {$m eq "NULL"} { error "scan: no cell $master in the library" }
    odb::dbInst_destroy $old
    set new [odb::dbInst_create $::block $m $n]
    foreach {p net} $nets { [$new findITerm $p] connect $net }
}
proc scan {n master net shift} {
    swap $n $master; set i [the_inst $n]
    [$i findITerm SCD] connect $net; [$i findITerm SCE] connect $shift
    return [[$i findITerm Q] getNet]
}
set ::scan_nets 0
scan_netlist
puts [exec python3 $::env(REV1)/layout/scan.py $::env(OUT) $::env(PLATFORM_DIR)/lib/sg13g2_stdcell_typ_1p20V_25C.lib $scan_dir/scan_plan.tcl $scan_dir/memories.txt {*}[expr {[info exists ::env(SCAN_PLACES)] ? [list $::env(SCAN_PLACES)] : {}}]]
source $scan_dir/scan_plan.tcl
file delete $::env(OUT)
