# openroad -exit layout/timing.tcl: speed of a finished stage in one corner.
# CORNER = slow (1.08 V, 125 C), typ (1.20 V, 25 C) or fast (1.32 V, -40 C); ODB, SDC =
# the stage's database and constraints; SPEF = wires after routing (without it the wire
# lengths are estimated from the placement, or with GROUTE=1 from a global routing).
set pdk $::env(IHP_PDK)/ihp-sg13g2/libs.ref
set c $::env(CORNER)
lassign [dict get {slow {slow_1p08V_125C slow_1p08V_125C} typ {typ_1p20V_25C typ_1p20V_25C} fast {fast_1p32V_m40C fast_1p32V_m55C}} $c] std ram
read_liberty $::env(PLATFORM_DIR)/lib/sg13g2_stdcell_$std.lib
foreach m {1P_512x64 1P_256x48 1P_2048x64 1P_64x64 1P_256x64 2P_512x32 2P_512x8 2P_256x8 2P_256x16} {
    read_liberty $pdk/sg13g2_sram/lib/RM_IHPSG13_${m}_c2_bm_bist_$ram.lib
}
read_liberty $pdk/sg13g2_io/lib/sg13g2_io_[dict get {slow slow_1p08V_3p0V_125C typ typ_1p2V_3p3V_25C fast fast_1p32V_3p6V_m40C} $c].lib
sta::set_crpr_enabled 0   ;# see clock_ends.tcl
read_db $::env(ODB)
read_sdc $::env(SDC)
# the setting of the RAM bus delays that the boot ROM would find in this corner
source [file dirname [info script]]/ram_delay.sdc
ram_delay [expr {[info exists ::env(SETTING)] ? $::env(SETTING) : [dict get {slow 7 typ 12 fast 19} $c]}]
if {[info exists ::env(SPEF)]} { read_spef $::env(SPEF) } else {
    source $::env(PLATFORM_DIR)/setRC.tcl
    if {[info exists ::env(GROUTE)]} {
        source $::env(PLATFORM_DIR)/fastroute.tcl
        global_route -congestion_iterations 10 -allow_congestion -use_cugr
        estimate_parasitics -global_routing
    } else { estimate_parasitics -placement }
}
# "inside" = register to register, "all" = with the pins. A path must be read before the
# next search: that search deletes it.
proc speed {what clk args} {
    if {[get_clocks -quiet $clk] eq ""} return
    set w [lindex [find_timing_paths -path_delay max {*}$args] 0]
    if {$w eq ""} return
    set s [get_property $w slack]; set p [get_property [get_clocks $clk] period]
    puts [format "SPEED %-5s %-8s %-7s slack %8.3f ns, period %.3f ns, %.1f MHz" $::c $clk $what $s $p [expr {1000.0 / ($p - $s)}]]
}
foreach clk {clk usb_clk rwds tck} {
    speed inside $clk -path_group $clk -from [get_clocks $clk] -through [all_registers -data_pins]
    speed all $clk -path_group $clk
}
speed reset clk -path_group asynchronous
speed outputs clk -to [all_outputs]
foreach {what d} {SETUP max HOLD min} {
    set n [llength [find_timing_paths -path_delay $d -slack_max 0 -group_path_count 100000 -endpoint_path_count 1]]
    puts "$what $c worst [format %.3f [worst_slack -$d]] ns, $n ends too late or early, together [format %.1f [total_negative_slack -$d]] ns"
}
report_checks -path_delay max -from [all_registers -clock_pins] -to [all_registers -data_pins] -format full_clock_expanded -fields {slew cap fanout}
report_design_area

# The RAM bus of the whole chip, both ways: how long the data is steady at the RAM before and
# after its clock edge, and at our registers before and after the delayed RWDS edge. The RAM
# needs 0.5 ns on both sides and its data may be 0.45 ns early or late against RWDS; the
# board's wires take a part of the rest.
proc arrivals {delay ports args} {
    set t {}
    foreach p [find_timing_paths -path_delay $delay -to [get_ports $ports] -group_path_count 200 -endpoint_path_count 1 {*}$args] {
        lappend t [get_property [lindex [get_property $p points] end] arrival]
    }
    return [lsort -real $t]
}
if {[get_ports -quiet MEM_CK] ne ""} {
    unset_path_exceptions -to [get_ports {MEM_CK* MEM_DQ* MEM_RWDS*}]
    set_output_delay 0 -clock clk [get_ports {MEM_CK* MEM_DQ* MEM_RWDS*}]
    set half [expr {[get_property [get_clocks clk] period] / 2.0}]
    set in [get_ports CLK48]; set dq {MEM_DQ? MEM_RWDS}
    foreach {edge from other} {first rise fall second fall rise} {
        set ck [concat [arrivals min {MEM_CK MEM_CK_N} -${from}_from $in] [arrivals max {MEM_CK MEM_CK_N} -${from}_from $in]]
        set ck [lsort -real $ck]
        set steady [lindex [arrivals max $dq -${from}_from $in] end]
        set change [expr {[lindex [arrivals min $dq -${other}_from $in] 0] + ($from eq "rise" ? 0 : 2 * $half)}]
        puts [format "RAMBUS $c write, $edge byte: steady %.2f ns before the clock and %.2f ns after it" \
            [expr {[lindex $ck 0] - $steady}] [expr {$change - [lindex $ck end]}]]
    }
    set late [lindex [arrivals max $dq -from [all_registers -clock_pins]] end]
    puts [format "RAMBUS $c slowest data register seen at a pin at %.2f ns, chosen at %.2f ns" $late [expr {2 * $half + [lindex [arrivals min $dq -rise_from $in] 0]}]]
    foreach d {max min} { set rx($d) [get_property [lindex [find_timing_paths -path_delay $d -from [get_ports {MEM_DQ?}]] 0] slack] }
    puts [format "RAMBUS $c read: spare %.2f ns before the delayed RWDS edge and %.2f ns after it" $rx(max) $rx(min)]
}
