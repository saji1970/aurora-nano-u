# openroad -exit layout/ir.tcl: how much of the supply voltage is lost on the way from the power
# pads to the cells, for the power that layout/power.tcl finds (same variables). Takes 15 GB, 15 minutes.
# The tool would take every strap that is a pin of the grid, all over the chip, for a perfect supply
# (and find 11 mV). The current really comes in at 9 pads for VDD and 9 for VSS, through the ring in the
# pads and the straps next to them. So only the ends of the straps within NEAR um (default 120) of such
# a pad count as supply. The metal inside the pads and the bond wires are not in this figure.
source [file join [file dirname [info script]] power.tcl]
set block [ord::get_db_block]; set near [expr {([info exists ::env(NEAR)] ? $::env(NEAR) : 120) * 1000}]
foreach {net volt type} {VDD 1.2 sg13g2_IOPadVdd VSS 0 sg13g2_IOPadVss} {
    set pads {}; set all {}
    foreach i [$block getInsts] {
        set m [[$i getMaster] getName]
        if {[string match sg13g2_IOPad* $m]} { lappend all [$i getBBox] }
        if {$m eq $type} { lappend pads [$i getBBox] }
    }
    set f [open $::env(OUT).$net.pads w]; set n 0
    foreach sw [[$block findNet $net] getSWires] { foreach s [$sw getWires] {
        if {[$s isVia] || [[$s getTechLayer] getName] ne "TopMetal2"} continue
        set x0 [$s xMin]; set y0 [$s yMin]; set x1 [$s xMax]; set y1 [$s yMax]
        if {max($x1 - $x0, $y1 - $y0) > 100000} continue
        # the end that lies in the ring of the pads: the one closer to the edge of the chip
        set d [$block getDieArea]; set cx [expr {([$d xMin] + [$d xMax]) / 2}]; set cy [expr {([$d yMin] + [$d yMax]) / 2}]
        if {$x1 - $x0 > $y1 - $y0} { set y [expr {($y0 + $y1) / 2}]; set x [expr {$x0 < $cx ? $x0 + 2000 : $x1 - 2000}] } \
        else { set x [expr {($x0 + $x1) / 2}]; set y [expr {$y0 < $cy ? $y0 + 2000 : $y1 - 2000}] }
        foreach p $pads {
            set dx [expr {abs(([$p xMin] + [$p xMax]) / 2 - $x)}]; set dy [expr {abs(([$p yMin] + [$p yMax]) / 2 - $y)}]
            if {$dx <= $near && $dy <= $near} { puts $f "[expr {$x / 1000.0}],[expr {$y / 1000.0}],3,$volt"; incr n; break }
        }
    } }
    close $f
    puts "ir: $net comes in at [llength $pads] pads, $n straps"
    set_pdnsim_net_voltage -net $net -voltage $volt
    check_power_grid -net $net
    analyze_power_grid -net $net -voltage_file $::env(OUT).$net -vsrc $::env(OUT).$net.pads
}
