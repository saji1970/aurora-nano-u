# layout7/or.sh layout7/report.tcl STAGE CORNER=slow|typ|fast [SPEF=file] [POWER=1 MHZ=...]
# speed, early paths, size and power of a stage. Without SPEF (the drawn wires) the wires are estimated,
# with NOWIRES=1 left out (before the cells have places).
# POWER=1: as busy as the self test was in layout7/gatesim.sh (its part PART, 1 = CPU and NPU)
source $::env(REV1)/layout7/libs.tcl
if {[info exists ::env(SPEF)]} { read_spef $::env(SPEF) } elseif {![info exists ::env(NOWIRES)]} { estimate_parasitics -placement }
if {![string match *1_synth* $::env(ODB)] && ![string match *2_* $::env(ODB)] && ![string match *3_* $::env(ODB)]} { set_propagated_clock [all_clocks] }
foreach clk {clk usb_clk rwds} {
    set w [lindex [find_timing_paths -path_delay max -path_group $clk] 0]; if {$w eq ""} continue
    set s [get_property $w slack]; set p [get_property [get_clocks $clk] period]
    puts [format "SPEED %-5s %-8s slack %8.1f ps of %.0f: %.0f MHz" $c $clk $s $p [expr {1e6 / ($p - $s)}]]
}
foreach {what d} {SETUP max HOLD min} {
    set n [llength [find_timing_paths -path_delay $d -slack_max 0 -group_path_count 100000 -endpoint_path_count 1]]
    puts "$what $c worst [format %.1f [worst_slack -$d]] ps, $n ends too late or early, together [format %.0f [total_negative_slack -$d]] ps"
}
if {[info exists ::env(PATH1)]} { report_checks -path_delay max -path_group clk -format full_clock_expanded -fields {slew cap fanout} }
report_design_area
if {[info exists ::env(POWER)]} {
    if {[info exists ::env(MHZ)]} { create_clock -name clk -period [expr {1e6 / $::env(MHZ)}] [get_ports clk]; if {![string match *3_* $::env(ODB)]} { set_propagated_clock [get_clocks clk] } }
    set a [open /work/gates7/activity-[expr {[info exists ::env(PART)] ? $::env(PART) : 1}]]; set n [open /work/gates7/gates.names]; set block [ord::get_db_block]
    gets $a seen; set missing 0; array set count {flop 0 switch 0 memory 0}; array set sum {flop 0.0 switch 0.0 memory 0.0}
    while {[gets $n line] >= 0} {
        lassign [split $line "\t"] kind name want; gets $a busy
        set share [expr {double($busy) / $seen}]; incr count($kind); set sum($kind) [expr {$sum($kind) + $share}]
        set inst [$block findInst $name]; if {$inst eq "NULL"} { incr missing; continue }
        set t [$inst findITerm $want]; if {$t eq "NULL" || [$t getNet] eq "NULL"} continue
        set p [get_pins -of_objects [get_nets [[$t getNet] getName]] -filter "direction==output"]; if {$p eq ""} continue
        if {$kind eq "flop"} { set_power_activity -pins $p -activity $share -duty 0.5 } \
        else { set_power_activity -pins $p -activity [expr {min($share, 1 - $share)}] -duty $share }
    }
    puts "ACTIVITY $seen clocks looked at, $missing names not found"
    foreach k {flop switch memory} { puts [format "ACTIVITY %s: %d, busy %.1f %% of the clocks" $k $count($k) [expr {100 * $sum($k) / $count($k)}]] }
    report_power
}
