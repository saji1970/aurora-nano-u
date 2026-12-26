# Reading from the RAM: data and RWDS change together, at most 0.45 ns apart, on both edges of
# RWDS. The edge that sends a byte also takes it in, a quarter of a clock later, behind the delay
# cells: setup counts within the same edge, hold against the byte of the next edge.
set dq [get_ports MEM_DQ?]
foreach edge {{} -clock_fall} {
    set_input_delay -max 0.45 -clock rwds {*}$edge -add_delay $dq
    set_input_delay -min -0.45 -clock rwds {*}$edge -add_delay $dq
}
foreach {same other} {rise fall fall rise} {
    set_multicycle_path 0 -setup -${same}_from rwds -through $dq -${same}_to rwds
    set_false_path -hold -${same}_from rwds -through $dq -${same}_to rwds
    set_false_path -setup -${same}_from rwds -through $dq -${other}_to rwds
}
