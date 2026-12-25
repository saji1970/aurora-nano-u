# openroad -exit layout/timing.tcl: speed of a finished stage in one corner.
# CORNER = slow (1.08 V, 125 C), typ (1.20 V, 25 C) or fast (1.32 V, -40 C); ODB, SDC =
# the stage's database and constraints; SPEF = wires after routing (without it the wire
# lengths are estimated from the placement, or with GROUTE=1 from a global routing).
set pdk $::env(IHP_PDK)/ihp-sg13g2/libs.ref
set c $::env(CORNER)
lassign [dict get {slow {slow_1p08V_125C slow_1p08V_125C} typ {typ_1p20V_25C typ_1p20V_25C} fast {fast_1p32V_m40C fast_1p32V_m55C}} $c] std ram
read_liberty $::env(PLATFORM_DIR)/lib/sg13g2_stdcell_$std.lib
foreach m {1P_512x64 1P_256x48 2P_512x32 2P_512x8 2P_256x8 2P_256x16} {
    read_liberty $pdk/sg13g2_sram/lib/RM_IHPSG13_${m}_c2_bm_bist_$ram.lib
}
read_db $::env(ODB)
read_sdc $::env(SDC)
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
    set w [lindex [find_timing_paths -path_delay max {*}$args] 0]
    if {$w eq ""} return
    set s [get_property $w slack]; set p [get_property [get_clocks $clk] period]
    puts [format "SPEED %-5s %-8s %-7s slack %8.3f ns, period %.3f ns, %.1f MHz" $::c $clk $what $s $p [expr {1000.0 / ($p - $s)}]]
}
foreach clk {clk usb_clk rwds} {
    speed inside $clk -path_group $clk -from [get_clocks $clk] -through [all_registers -data_pins]
    speed all $clk -path_group $clk
}
speed reset clk -path_group asynchronous
speed outputs clk -to [all_outputs]
set h [lindex [find_timing_paths -path_delay min] 0]
puts "HOLD  $c [get_property $h slack]"
report_checks -path_delay max -from [all_registers -clock_pins] -to [all_registers -data_pins] -format full_clock_expanded -fields {slew cap fanout}
report_design_area
