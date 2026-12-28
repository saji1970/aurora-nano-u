# openroad -exit layout/early.tcl: the pins where data comes too early (less than 0.05 ns to spare)
# in one CORNER, as "EARLY slack pin"; variables as for layout/timing.tcl. layout/early.py makes
# the list for layout/hold.tcl from the output of all three corners.
source [file join [file dirname [info script]] timing.tcl]
foreach p [find_timing_paths -path_delay min -slack_max 0.05 -group_path_count 100000 -endpoint_path_count 1] {
    puts "EARLY [get_property $p slack] [get_property [get_property $p endpoint] full_name]"
}
