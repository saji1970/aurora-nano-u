# layout7/or.sh layout7/slow.tcl STAGE CORNER=slow [SPEF=file]: which blocks the slowest paths run between, slowest first
source $::env(REV1)/layout7/libs.tcl
if {[info exists ::env(SPEF)]} { read_spef $::env(SPEF) } else { estimate_parasitics -placement }
if {![string match *3_* $::env(ODB)]} { set_propagated_clock [all_clocks] }
proc short {pin} { set l [split [string map {u_cva6.gen_cva6.i_cva6. "" gen_cache_subsystem.i_cache_subsystem caches} $pin] "./"]; join [lrange $l 0 [expr {min(2, [llength $l] - 3)}]] / }
set T [get_property [get_clocks clk] period]; array set worst {}; array set n {}
foreach p [find_timing_paths -path_delay max -group_path_count 60000 -endpoint_path_count 1 -path_group clk] {
    set k "[short [get_full_name [get_property $p startpoint]]] > [short [get_full_name [get_property $p endpoint]]]"; set need [expr {$T - [get_property $p slack]}]
    if {![info exists worst($k)]} { set worst($k) $need; set n($k) 0 }; incr n($k)
    incr h([expr {int($need / 500)}])
}
puts "paths by the clock period they need:";
foreach b [lsort -integer [array names h]] { puts [format "HIST %5d-%5d ps %6d" [expr {$b * 500}] [expr {$b * 500 + 500}] $h($b)] }
set l {}; foreach k [array names worst] { lappend l [list $worst($k) $n($k) $k] }
foreach x [lrange [lsort -real -decreasing -index 0 $l] 0 59] { puts [format "NEED %6.0f ps %6d %s" {*}$x] }
