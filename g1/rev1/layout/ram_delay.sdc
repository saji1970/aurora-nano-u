# The two adjustable delays of the RAM bus (g1r1_quarter_delay): the timing tools have to know which
# of the 32 settings they look at, or they mix the shortest with the longest.
proc ram_delay {setting} {
    set n 0
    foreach i [[ord::get_db_block] getInsts] {
        if {![regexp {g_delay_sel\W+(\d+)\W.*u_m$} [$i getName] all bit]} continue
        set_case_analysis [expr {$setting >> $bit & 1}] [get_pins "[$i getName]/S"]; incr n
    }
    if {$n != 62} { error "RAM bus: $n selectors, not 62" }
}
