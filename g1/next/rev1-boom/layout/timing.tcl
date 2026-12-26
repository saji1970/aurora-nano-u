# openroad -exit timing.tcl: speed inside the core at one stage. CORNER = slow or typ, ODB, SDC;
# wires are estimated from the placement (WIRES=none: no wires yet, right after synthesis).
set pdk $::env(IHP_PDK)/ihp-sg13g2/libs.ref; set c $::env(CORNER)
set v [dict get {slow slow_1p08V_125C typ typ_1p20V_25C} $c]
read_liberty $::env(PLATFORM_DIR)/lib/sg13g2_stdcell_$v.lib
foreach m {1P_64x64_c2_bm_bist 1P_512x64_c2_bm_bist 1P_512x32_c2_bm_bist 1P_512x16_c2_bm_bist 2P_64x32_c2 2P_512x32_c2_bm_bist
           2P_1024x16_c2_bm_bist 2P_256x32_c2_bm_bist 2P_256x16_c2_bm_bist 2P_256x8_c2_bm_bist 2P_64x22_c2_bm_bist} {
    read_liberty $pdk/sg13g2_sram/lib/RM_IHPSG13_${m}_$v.lib
}
read_db $::env(ODB)
read_sdc $::env(SDC)
if {$::env(WIRES) ne "none"} { source $::env(PLATFORM_DIR)/setRC.tcl; estimate_parasitics -placement }
set period [get_property [get_clocks clk] period]
proc speed {what args} {
    set s [get_property [lindex [find_timing_paths -path_delay max {*}$args] 0] slack]
    puts [format "SPEED %-5s %-7s slack %8.3f ns, %.1f MHz" $::c $what $s [expr {1000.0 / ($::period - $s)}]]
}
speed all
speed inside -from [all_registers -clock_pins] -to [all_registers -data_pins]
report_checks -path_delay max -from [all_registers -clock_pins] -to [all_registers -data_pins] -format full_clock_expanded -fields {slew cap fanout}
foreach p [find_timing_paths -path_delay max -from [all_registers -clock_pins] -to [all_registers -data_pins] -group_path_count 40 -unique_paths_to_endpoint] {
    puts "PATH [get_property $p slack] [get_property [get_property $p startpoint] full_name] -> [get_property [get_property $p endpoint] full_name]"
}
report_design_area
