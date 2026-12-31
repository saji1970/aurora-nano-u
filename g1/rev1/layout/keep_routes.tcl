# Hours of wiring come before the antenna repair, which moves cells and can fail for want of room.
# This saves the chip in front of it, as before_antennas.odb
rename repair_antennas repair_antennas_only
proc repair_antennas {args} {
    write_db $::env(RESULTS_DIR)/before_antennas.odb
    repair_antennas_only {*}$args
}
