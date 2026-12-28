# openroad -exit layout/ir.tcl: how much of the supply voltage is lost on the way from the power
# pads to the cells, for the power that layout/power.tcl finds (same variables). Takes up to 15 GB.
source [file join [file dirname [info script]] power.tcl]
foreach {net volt} {VDD 1.2 VSS 0} {
    set_pdnsim_net_voltage -net $net -voltage $volt
    check_power_grid -net $net
    analyze_power_grid -net $net -voltage_file $::env(OUT).$net
}
