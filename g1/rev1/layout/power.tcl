# openroad -exit layout/power.tcl: power of a finished stage, typical chip (1.20 V, 25 C).
# ODB, SDC = the stage's database and constraints. ACTIVITY and NAMES = the file written by
# the gate simulation with +activity= and the names from layout/gates.py: then every
# flip-flop and clock switch is as busy as it was there. Without them the tool guesses.
set pdk $::env(IHP_PDK)/ihp-sg13g2/libs.ref
read_liberty $::env(PLATFORM_DIR)/lib/sg13g2_stdcell_typ_1p20V_25C.lib
foreach m {1P_512x64 1P_256x48 1P_2048x64 1P_64x64 1P_256x64 2P_512x32 2P_512x8 2P_256x8 2P_256x16} {
    read_liberty $pdk/sg13g2_sram/lib/RM_IHPSG13_${m}_c2_bm_bist_typ_1p20V_25C.lib
}
read_liberty $pdk/sg13g2_io/lib/sg13g2_io_typ_1p2V_3p3V_25C.lib
read_db $::env(ODB)
read_sdc $::env(SDC)
source $::env(PLATFORM_DIR)/setRC.tcl
estimate_parasitics -placement
puts "POWER guessed activity"
report_power
if {[info exists ::env(ACTIVITY)]} {
    set a [open $::env(ACTIVITY)]; set n [open $::env(NAMES)]; set block [ord::get_db_block]
    gets $a seen; set missing 0; array set count {flop 0 switch 0 memory 0}; array set sum {flop 0.0 switch 0.0 memory 0.0}
    while {[gets $n line] >= 0} {
        lassign [split $line "\t"] kind name want; gets $a busy
        set share [expr {double($busy) / $seen}]; incr count($kind); set sum($kind) [expr {$sum($kind) + $share}]
        set inst [$block findInst $name]
        if {$inst eq "NULL"} { incr missing; continue }
        foreach t [$inst getITerms] {
            set pin [[$t getMTerm] getName]
            if {$kind eq "flop" ? $pin in {Q Q_N} : $pin eq $want} {
                if {[$t getNet] eq "NULL"} continue
                # an enable: on for this share of the clocks; its own changes hardly matter
                set p [get_pins -of_objects [get_nets [[$t getNet] getName]] -filter "direction==output"]
                if {$kind eq "flop"} { set_power_activity -pins $p -activity $share -duty 0.5 } \
                else { set_power_activity -pins $p -activity [expr {min($share, 1 - $share)}] -duty $share }
            }
        }
    }
    puts "ACTIVITY $seen clocks looked at, $missing names not found"
    foreach k {flop switch memory} { if {$count($k)} { puts [format "ACTIVITY %s: %d, busy %.1f %% of the clocks" $k $count($k) [expr {100 * $sum($k) / $count($k)}]] } }
    puts "POWER activity of the test program"
    report_power
}
