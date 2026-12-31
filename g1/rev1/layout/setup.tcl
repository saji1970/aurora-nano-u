# openroad -exit layout/setup.tcl: makes the paths of the finished wiring ODB that are too slow in a
# slow chip faster (bigger cells, buffers) and writes OUT and OUT.rewire, the nets whose wires
# no longer fit; layout/eco.tcl draws those again. Always compare OUT with the design (layout/same.py) before going on.
set pdk $::env(IHP_PDK)/ihp-sg13g2/libs.ref
read_liberty $::env(PLATFORM_DIR)/lib/sg13g2_stdcell_slow_1p08V_125C.lib
foreach m {1P_512x64 1P_256x48 1P_2048x64 1P_64x64 1P_256x64 2P_512x32 2P_512x8 2P_256x8 2P_256x16} {
    read_liberty $pdk/sg13g2_sram/lib/RM_IHPSG13_${m}_c2_bm_bist_slow_1p08V_125C.lib
}
read_liberty $pdk/sg13g2_io/lib/sg13g2_io_slow_1p08V_3p0V_125C.lib
sta::set_crpr_enabled 0   ;# see clock_ends.tcl
read_db $::env(ODB)
read_sdc $::env(SDC)
set_propagated_clock [all_clocks]
# The repair works with estimated wires. Made 12 % worse they give the same worst slack as the
# drawn ones (-0.72 and -0.81 ns).
set f [open $::env(PLATFORM_DIR)/setRC.tcl]
foreach line [split [read $f] \n] {
    if {![string match "*-via*" $line]} { regsub -all {(-(?:capacitance|resistance)) +([0-9.eE+-]+)} $line {\1 [expr {\2 * 1.12}]} line }
    eval $line
}
close $f
foreach l {Metal2 Metal3 Metal4 Metal5} { set_global_routing_layer_adjustment $l 0.05 }
set_routing_layers -signal Metal2-Metal5
global_route -start_incremental -allow_congestion
estimate_parasitics -global_routing
puts "setup: worst [worst_slack -max] ns before"
set_dont_use {sg13g2_IOPad* sg13g2_lgcp_1 sg13g2_sighold sg13g2_dfrbp_2}
set block [ord::get_db_block]
foreach i [$block getInsts] { if {[regexp {^ram_(gate|pad)_|g_delay\W+\d+\W+u_d$} [$i getName]]} { $i setDoNotTouch 1 } }
# a net's wires fit as long as it has the same pins of the same cells
proc nets {} {
    set all [dict create]
    foreach n [[ord::get_db_block] getNets] {
        if {[$n getSigType] in {POWER GROUND}} continue
        set pins {}
        foreach t [$n getITerms] { set i [$t getInst]; lappend pins "[$i getName] [[$t getMTerm] getName] [[$i getMaster] getName]" }
        dict set all [$n getName] [lsort $pins]
    }
    return $all
}
set before [nets]
# no pin swaps: together with new buffers they left three inputs on the wrong net (found by layout/same.py)
repair_timing -setup -skip_pin_swap -setup_margin 0.1 -repair_tns 100 -skip_crpr -skip_last_gasp -max_repairs_per_pass 20
puts "setup: worst [worst_slack -max] ns after"
set f [open $::env(OUT).rewire w]; set n 0
dict for {name pins} [nets] {
    if {![dict exists $before $name] || [dict get $before $name] ne $pins} { puts $f $name; incr n }
}
close $f
puts "setup: $n nets to wire again"
write_db $::env(OUT)
