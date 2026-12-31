# openroad -exit layout/stronger.tcl: for the last few slow paths, after setup.tcl. Measures with
# the real wires (SPEF) in a slow chip and tries every stronger version of each gate on the worst
# path, keeps what helps, and goes on until TARGET ns are to spare (0.1). Writes OUT, the list
# "cell<TAB>type" that eco.tcl reads as SIZES. The wires stay as they are, so every try is exact.
# SIZES = changes already chosen. DELAYS = "buffer<TAB>ns": clock buffers that get this delay
# instead of their own, to try out moving a clock before eco.tcl puts the delay cells in.
set pdk $::env(IHP_PDK)/ihp-sg13g2/libs.ref
read_liberty $::env(PLATFORM_DIR)/lib/sg13g2_stdcell_slow_1p08V_125C.lib
foreach m {1P_512x64 1P_256x48 1P_2048x64 1P_64x64 1P_256x64 2P_512x32 2P_512x8 2P_256x8 2P_256x16} {
    read_liberty $pdk/sg13g2_sram/lib/RM_IHPSG13_${m}_c2_bm_bist_slow_1p08V_125C.lib
}
read_liberty $pdk/sg13g2_io/lib/sg13g2_io_slow_1p08V_3p0V_125C.lib
sta::set_crpr_enabled 0   ;# see clock_ends.tcl
read_db $::env(ODB)
read_sdc $::env(SDC)
read_spef $::env(SPEF)
set target [expr {[info exists ::env(TARGET)] ? $::env(TARGET) : 0.1}]
proc rows {name} {
    if {![info exists ::env($name)]} { return {} }
    set f [open $::env($name)]; set r [split [string trim [read $f]] \n]; close $f
    return $r
}
proc cell {name} {
    set c [get_cells -quiet $name]
    if {$c eq ""} { set c [get_cells -quiet [string map {\[ \\\[ \] \\\]} $name]] }
    return $c
}
proc stronger {type} {
    if {![regexp {^(sg13g2_\w+?)_(\d+)$} $type - base n]} { return {} }
    set r {}
    foreach k {1 2 4 8 16} {
        if {$k > $n && [[ord::get_db] findMaster ${base}_$k] ne "NULL"} { lappend r ${base}_$k }
    }
    return $r
}
array set chosen {}
foreach row [rows SIZES] { lassign [split $row \t] n type; replace_cell [cell $n] $type; set chosen($n) $type }
foreach row [rows DELAYS] {
    lassign [split $row \t] n ns
    set_assigned_delay -cell -from [get_pins $n/A] -to [get_pins $n/X] $ns
}
for {set round 0} {$round < 40 && [worst_slack -max] < $target} {incr round} {
    # only the clock's own group: the worst path of all can belong to the reset
    set path [lindex [find_timing_paths -path_delay max -path_group clk] 0]
    set names {}
    foreach q [get_property $path points] { lappend names [file dirname [get_property [get_property $q pin] full_name]] }
    set changed 0
    foreach n [lsort -unique $names] {
        # not the RAM bus, the clock, the flip-flops or the pads
        if {[regexp {ram_(gate|pad)_|g_delay|clkbuf|delaybuf|_reg|DFF|pad_} $n]} continue
        set c [cell $n]
        if {$c eq ""} continue
        set old [get_property $c ref_name]; set best $old
        set worst [worst_slack -max]; set total [total_negative_slack -max]
        foreach type [stronger $old] {
            replace_cell $c $type
            set w [worst_slack -max]; set t [total_negative_slack -max]
            if {$w > $worst + 0.004 || ($w >= $worst && $t > $total + 1)} { set worst $w; set total $t; set best $type }
        }
        if {[get_property $c ref_name] ne $best} { replace_cell $c $best }
        if {$best ne $old} { incr changed; set chosen($n) $best }
    }
    puts "stronger: round $round, worst [worst_slack -max] ns, together [total_negative_slack -max] ns, $changed changed"
    if {!$changed} break
}
set f [open $::env(OUT) w]
foreach n [lsort [array names chosen]] { puts $f "$n\t$chosen($n)" }
close $f
puts "stronger: [array size chosen] cells, worst [worst_slack -max] ns late, [worst_slack -min] ns early"
